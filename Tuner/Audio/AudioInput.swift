import AVFoundation
import CoreAudio
import Foundation
import TunerCore

/// One analysis result, delivered ~47 times a second.
struct AnalysisFrame: Sendable {
    /// Which capture session produced this frame; stale sessions are ignored by the model.
    var session: Int
    var estimate: PitchEstimate?
    /// Input level of the analysed hop, dBFS.
    var levelDB: Double
    /// Monotonic seconds (ProcessInfo.systemUptime).
    var time: Double
}

enum AudioInputError: LocalizedError {
    case noInput
    case deviceSelection(OSStatus)

    var errorDescription: String? {
        switch self {
        case .noInput: "No audio input is available."
        case .deviceSelection(let s): "Couldn't switch to the selected microphone (error \(s))."
        }
    }
}

/// Captures microphone audio (or a synthetic demo performance) and runs pitch detection
/// on a private serial queue. Analysis state is confined to `queue`; engine lifecycle to main.
final class AudioInput: @unchecked Sendable {
    /// Called on the analysis queue for each frame.
    var onFrame: (@Sendable (AnalysisFrame) -> Void)?
    /// Called on the main queue when the running engine's configuration changed underneath us
    /// (device unplugged, default device or sample rate changed). The engine has stopped.
    var onConfigurationChange: (@MainActor () -> Void)?

    private let queue = DispatchQueue(label: "com.fourthvalve.tuner.analysis", qos: .userInteractive)
    private let hop = 1024
    /// Seconds of raw multichannel input kept for diagnostic clips.
    private let diagnosticSeconds = 5.0

    // Main thread.
    private var engine: AVAudioEngine?
    private var demoTimer: DispatchSourceTimer?
    private var configObserver: NSObjectProtocol?
    private var nextSession = 0

    // Queue-confined.
    private var frequencyRange: ClosedRange<Double> = 30...1500
    private var session = 0
    private var detector: PitchDetector?
    private var samples: [Float] = []
    private var pending: [Float] = []
    private var demo: DemoPerformance?
    private var channelEnergy: [Double] = []
    private var activeChannel = 0
    private var diagnostic: [[Float]] = []
    private var diagnosticRate = 48_000.0
    private var diagnosticLog: [String] = []

    // MARK: Microphone

    /// Starts capture and returns the session id that its frames will carry.
    @MainActor
    func start(deviceID: AudioDeviceID?) throws -> Int {
        stop()
        let session = beginSession()
        let engine = AVAudioEngine()
        let input = engine.inputNode

        if let deviceID, let unit = input.audioUnit {
            var id = deviceID
            let status = AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                &id, UInt32(MemoryLayout<AudioDeviceID>.size))
            if status != noErr { throw AudioInputError.deviceSelection(status) }
        }

        // The hardware-side format is authoritative right after a device switch.
        let hardware = input.inputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0 else { throw AudioInputError.noInput }

        // format: nil lets the node use its own current format (passing one that disagrees with
        // the hardware raises an uncatchable exception). The real rate is read from each buffer.
        // @Sendable: runs on an audio thread, so it must not inherit this method's main-actor isolation.
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(hop), format: nil) { @Sendable [weak self] buffer, _ in
            guard let self, let data = buffer.floatChannelData else { return }
            let n = Int(buffer.frameLength)
            let channelCount = Int(buffer.format.channelCount)
            let channels = (0..<min(channelCount, 4)).map { Array(UnsafeBufferPointer(start: data[$0], count: n)) }
            let rate = buffer.format.sampleRate
            self.queue.async { self.ingest(channels: channels, sampleRate: rate, session: session) }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onConfigurationChange?() }
        }
        self.engine = engine
        return session
    }

    /// Pitch search range for the current instrument; the detector is rebuilt on next audio.
    func setFrequencyRange(_ range: ClosedRange<Double>) {
        queue.sync {
            frequencyRange = range
            detector = nil
        }
    }

    // MARK: Demo

    /// Feeds a scripted synthetic performance through the real analysis path.
    @MainActor
    func startDemo(referenceA4: Double, range: ClosedRange<Int>) -> Int {
        stop()
        let session = beginSession()
        let sampleRate = 48_000.0
        queue.sync { demo = DemoPerformance(sampleRate: sampleRate, referenceA4: referenceA4, range: range) }

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: Double(hop) / sampleRate, leeway: .milliseconds(2))
        timer.setEventHandler { @Sendable [weak self] in  // runs on `queue`, not main
            guard let self, var demo = self.demo else { return }
            let chunk = demo.next(count: self.hop)
            self.demo = demo
            self.ingest(channels: [chunk], sampleRate: sampleRate, session: session)
        }
        timer.resume()
        demoTimer = timer
        return session
    }

    @MainActor
    func stop() {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        demoTimer?.cancel()
        demoTimer = nil
        queue.sync { demo = nil }
    }

    // MARK: Diagnostics

    /// Writes the last few seconds of raw input (all captured channels) as a WAV, plus a text
    /// log of what the detector heard over the same period.
    func saveDiagnosticClip(to url: URL) throws {
        let (channels, rate, log) = queue.sync { (diagnostic, diagnosticRate, diagnosticLog) }
        guard let first = channels.first, !first.isEmpty,
              // The channels: initializer returns nil for >2 channels; a discrete layout works for any count.
              let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | UInt32(channels.count)),
              let format = Optional(AVAudioFormat(standardFormatWithSampleRate: rate, channelLayout: layout)),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(first.count))
        else { throw AudioInputError.noInput }
        buffer.frameLength = AVAudioFrameCount(first.count)
        for (c, samples) in channels.enumerated() {
            samples.withUnsafeBufferPointer { buffer.floatChannelData![c].update(from: $0.baseAddress!, count: samples.count) }
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
        let header = "rate=\(rate) channels=\(channels.count) analysedChannel=\(queue.sync { activeChannel + 1 })\n"
        try (header + log.joined(separator: "\n")).write(to: url.deletingPathExtension().appendingPathExtension("txt"), atomically: true, encoding: .utf8)
    }

    // MARK: Analysis (queue)

    @MainActor
    private func beginSession() -> Int {
        nextSession += 1
        let id = nextSession
        queue.sync {
            session = id
            detector = nil
            samples.removeAll(keepingCapacity: true)
            pending.removeAll(keepingCapacity: true)
            channelEnergy = []
            activeChannel = 0
            diagnostic = []
            diagnosticLog = []
        }
        return id
    }

    private func ingest(channels: [[Float]], sampleRate: Double, session: Int) {
        guard session == self.session, let first = channels.first, !first.isEmpty, sampleRate > 0 else { return }
        if detector == nil || detector?.sampleRate != sampleRate {
            detector = PitchDetector(
                sampleRate: sampleRate,
                minFrequency: frequencyRange.lowerBound, maxFrequency: frequencyRange.upperBound)
            samples.removeAll(keepingCapacity: true)
            pending.removeAll(keepingCapacity: true)
        }
        recordDiagnostic(channels, sampleRate: sampleRate)

        // Interfaces like the Scarlett expose several inputs (and loopback). Analyse the louder of
        // the first two, switching only on a sustained 6 dB difference so it doesn't flap.
        let candidates = min(2, channels.count)
        if channelEnergy.count != candidates { channelEnergy = Array(repeating: 0, count: candidates); activeChannel = 0 }
        for c in 0..<candidates {
            let e = channels[c].reduce(0) { $0 + Double($1 * $1) } / Double(channels[c].count)
            channelEnergy[c] = 0.8 * channelEnergy[c] + 0.2 * e
        }
        if let loudest = channelEnergy.indices.max(by: { channelEnergy[$0] < channelEnergy[$1] }),
           loudest != activeChannel, channelEnergy[loudest] > 4 * channelEnergy[activeChannel] {
            activeChannel = loudest
            samples.removeAll(keepingCapacity: true)
            pending.removeAll(keepingCapacity: true)
        }

        // Analyse once per hop, however large the delivered buffer (macOS often ignores the
        // requested tap size and hands over ~100 ms at a time).
        pending.append(contentsOf: channels[activeChannel])
        var offset = 0
        while pending.count - offset >= hop {
            let slice = pending[offset..<(offset + hop)]
            offset += hop
            analyze(Array(slice))
        }
        pending.removeFirst(offset)
    }

    private func analyze(_ hopSamples: [Float]) {
        guard let detector else { return }
        samples.append(contentsOf: hopSamples)
        if samples.count > detector.bufferSize { samples.removeFirst(samples.count - detector.bufferSize) }

        var sumSquares: Float = 0
        for s in hopSamples { sumSquares += s * s }
        let rms = sqrt(Double(sumSquares) / Double(hopSamples.count))
        let level = rms > 0 ? 20 * log10(rms) : -160
        let estimate = detector.analyze(samples)
        let time = ProcessInfo.processInfo.systemUptime

        if let e = estimate {
            diagnosticLog.append(String(format: "%.3f %.2fHz clarity=%.2f level=%.1fdB", time, e.frequency, e.clarity, e.levelDB))
        }
        if diagnosticLog.count > 600 { diagnosticLog.removeFirst(diagnosticLog.count - 500) }

        onFrame?(AnalysisFrame(session: session, estimate: estimate, levelDB: level, time: time))
    }

    private func recordDiagnostic(_ channels: [[Float]], sampleRate: Double) {
        if diagnostic.count != channels.count || diagnosticRate != sampleRate {
            diagnostic = Array(repeating: [], count: channels.count)
            diagnosticRate = sampleRate
        }
        let cap = Int(diagnosticSeconds * sampleRate)
        for c in channels.indices {
            diagnostic[c].append(contentsOf: channels[c])
            if diagnostic[c].count > cap + 48_000 { diagnostic[c].removeFirst(diagnostic[c].count - cap) }
        }
    }
}

/// A looping synthetic "player" for demo mode: long tones across the range, each attacked a
/// little out of tune and settling toward the note's textbook tendency, with gentle wobble.
struct DemoPerformance {
    let sampleRate: Double
    let referenceA4: Double
    /// The script, moved by octaves into the instrument's range.
    private let script: [(Int, Double, Double)]
    private var phase = 0.0
    private var elapsed = 0.0

    /// (concert MIDI, settle offset in cents, seconds held). Gaps between notes are silent.
    private static let baseScript: [(Int, Double, Double)] = [
        (46, 2, 3.0), (53, 3, 3.0), (58, -1, 3.0), (62, -13, 3.5), (65, 4, 3.0),
        (70, 1, 3.0), (60, -9, 3.0), (42, 16, 3.0), (66, 8, 2.5), (50, -3, 3.0),
    ]
    private static let gap = 0.45

    init(sampleRate: Double, referenceA4: Double, range: ClosedRange<Int>) {
        self.sampleRate = sampleRate
        self.referenceA4 = referenceA4
        // Keep clear of the extremes so every demo note is comfortably playable.
        let low = range.lowerBound + 6, high = max(low, range.upperBound - 6)
        script = Self.baseScript.map { note in
            var m = note.0
            while m < low { m += 12 }
            while m > high { m -= 12 }
            return (m, note.1, note.2)
        }
    }

    mutating func next(count: Int) -> [Float] {
        let total = script.reduce(0) { $0 + $1.2 + Self.gap }
        var t = elapsed.truncatingRemainder(dividingBy: total)
        elapsed += Double(count) / sampleRate
        for (midi, offset, length) in script {
            if t < length {
                // Attack ~25¢ off, settling exponentially, plus slow wobble.
                let settle = offset + (offset >= 0 ? -25 : 25) * exp(-t * 3)
                let wobble = 2.2 * sin(t * 2 * .pi * 0.7) + 0.8 * sin(t * 2 * .pi * 2.3)
                let cents = settle + wobble
                let f = referenceA4 * pow(2, (Double(midi) - 69 + cents / 100) / 12)
                let envelope = min(1, t / 0.08) * min(1, (length - t) / 0.1)
                return ToneSynth.render(
                    frequency: f, sampleRate: sampleRate, count: count,
                    amplitude: 0.25 * envelope, phase: &phase, noise: 0.01)
            }
            t -= length
            if t < Self.gap { return [Float](repeating: 0, count: count) }
            t -= Self.gap
        }
        return [Float](repeating: 0, count: count)
    }
}
