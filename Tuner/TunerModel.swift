import AppKit
import AVFoundation
import CoreAudio
import Foundation
import Observation
import TunerCore

struct TrailPoint: Sendable {
    var time: Double
    var midi: Int
    var cents: Double
}

enum InputStatus: Equatable {
    case idle
    case requestingPermission
    case denied
    case listening
    case demo
    case failed(String)
}

@Observable @MainActor
final class TunerModel {
    // MARK: Settings (persisted)

    /// Kept within 430...450 by the UI (Stepper range) and clamped on load. Never assign to it
    /// inside didSet: under @Observable that recurses forever.
    var referenceA4: Double {
        didSet {
            stabilizer.math = PitchMath(referenceA4: referenceA4)
            if status == .demo { startDemo() }  // the synthetic player follows the reference
            defaults.set(referenceA4, forKey: Keys.a4)
            updateDrone()
        }
    }
    /// Which instrument is being tuned. Switching starts a fresh session for it.
    var instrument: Instrument {
        didSet {
            guard instrument != oldValue else { return }
            if !launchOverride { defaults.set(instrument.rawValue, forKey: Keys.instrument) }
            notation = Self.loadNotation(for: instrument, defaults)
            setup = Self.loadSetup(for: instrument, defaults)
            droneMidi = Self.droneDefault(for: instrument)
            audio.setFrequencyRange(instrument.frequencyRange)
            liveTendencies.reset()
            tendencies = liveTendencies
            // A new capture session, so frames already queued for the old instrument are dropped.
            if status == .demo { startDemo() } else if isUsingMicrophone { startListening() } else { clearLive() }
        }
    }
    /// Note naming for the current instrument (remembered per instrument).
    var notation: Notation {
        didSet { defaults.set(notation.id, forKey: Keys.notation(instrument)) }
    }
    /// Physical variant for the current instrument (remembered per instrument).
    var setup: InstrumentSetup {
        didSet { defaults.set(setup.rawValue, forKey: Keys.setup(instrument)) }
    }
    /// ± cents counted as "in tune".
    var tolerance: Double {
        didSet { defaults.set(tolerance, forKey: Keys.tolerance) }
    }
    /// Selected input device UID; nil = system default.
    var inputDeviceUID: String? {
        didSet {
            defaults.set(inputDeviceUID, forKey: Keys.device)
            if isUsingMicrophone { startListening() }
        }
    }

    /// Set while applying `--instrument`, so a one-off launch doesn't change the saved choice.
    private var launchOverride = false

    /// Whether the settings sheet is open.
    var showingSettings = false

    // MARK: Drone

    var droneOn = false { didSet { updateDrone() } }
    /// Concert MIDI note of the drone.
    var droneMidi: Int = 46 { didSet { updateDrone() } }
    var droneVolume: Double = 0.5 { didSet { updateDrone() } }

    // MARK: Live state

    private(set) var reading: TunerReading?
    private(set) var levelDB: Double = -160
    private(set) var trail: [TrailPoint] = []
    /// Updated a few times a second (not per frame) so the 49-column map doesn't re-render at 47 Hz.
    private(set) var tendencies = TendencyTracker()
    private var liveTendencies = TendencyTracker()
    private var lastTendencyPublish = 0.0
    private(set) var status: InputStatus = .idle
    private(set) var devices: [AudioInputDevice] = []
    /// Transient message for the header (e.g. where a diagnostic clip was saved). Never input state.
    private(set) var notice: String?

    /// How much history the trail keeps, seconds.
    let trailSpan: Double = 10

    // MARK: Derived

    var fingering: Fingering? {
        reading.flatMap { instrument.fingering(forConcertMidi: $0.midi, setup: setup) }
    }

    func writtenName(concertMidi: Int) -> NoteName {
        notation.name(concertMidi: concertMidi)
    }

    var isInTune: Bool {
        guard let r = reading else { return false }
        return abs(r.cents) <= tolerance
    }

    // MARK: Private

    private let defaults: UserDefaults
    private let audio = AudioInput()
    private let drone = DronePlayer()
    private var stabilizer: PitchStabilizer
    /// Frames from any other capture session are stale and dropped.
    private var activeSession = -1

    private enum Keys {
        static let a4 = "referenceA4", instrument = "instrument"
        static let tolerance = "tolerance", device = "inputDeviceUID"
        static func notation(_ i: Instrument) -> String { "notation.\(i.rawValue)" }
        static func setup(_ i: Instrument) -> String { "setup.\(i.rawValue)" }
    }

    private static func loadNotation(for i: Instrument, _ d: UserDefaults) -> Notation {
        let id = d.string(forKey: Keys.notation(i))
        return i.notations.first { $0.id == id } ?? i.notations[0]
    }

    private static func loadSetup(for i: Instrument, _ d: UserDefaults) -> InstrumentSetup {
        let raw = d.string(forKey: Keys.setup(i))
        return i.setups.first { $0.rawValue == raw } ?? i.setups[0]
    }

    /// The usual tuning note: written C (concert B♭) for B♭ instruments and euphonium/trombone,
    /// written C4 (concert F3) for horn.
    private static func droneDefault(for i: Instrument) -> Int {
        switch i {
        case .euphonium, .trombone: 46
        case .trumpet, .clarinet: 58
        case .frenchHorn: 53
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let a4 = min(450, max(430, defaults.object(forKey: Keys.a4) as? Double ?? 440))
        referenceA4 = a4
        let instrument = Instrument(rawValue: defaults.string(forKey: Keys.instrument) ?? "") ?? .euphonium
        self.instrument = instrument
        notation = Self.loadNotation(for: instrument, defaults)
        setup = Self.loadSetup(for: instrument, defaults)
        droneMidi = Self.droneDefault(for: instrument)
        tolerance = defaults.object(forKey: Keys.tolerance) as? Double ?? 5
        inputDeviceUID = defaults.string(forKey: Keys.device)
        stabilizer = PitchStabilizer(math: PitchMath(referenceA4: a4))
        tendencies.minimumSamples = 25
        liveTendencies.minimumSamples = 25
        audio.setFrequencyRange(instrument.frequencyRange)

        audio.onFrame = { [weak self] frame in
            Task { @MainActor in self?.ingest(frame) }
        }
        audio.onConfigurationChange = { [weak self] in
            // Device unplugged / default changed / rate changed: the engine stopped. Rebuild.
            guard let self, self.isUsingMicrophone else { return }
            self.refreshDevices()
            self.startListening()
        }
        AudioDevices.observeChanges { [weak self] in
            guard let self else { return }
            self.refreshDevices()
            // Following the system default and it changed → follow it.
            // Also retries after a failure (e.g. no input existed until a mic was plugged in).
            if self.inputDeviceUID == nil, self.isUsingMicrophone { self.startListening() }
        }
    }

    private var isUsingMicrophone: Bool {
        switch status {
        case .listening, .failed: true
        default: false
        }
    }

    // MARK: Input control

    /// Initial start: honours the `--demo` launch flag.
    func start() {
        refreshDevices()
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "--instrument"), i + 1 < args.count,
           let chosen = Instrument(rawValue: args[i + 1]) {
            launchOverride = true
            instrument = chosen
            launchOverride = false
        }
        if ProcessInfo.processInfo.arguments.contains("--demo") {
            startDemo()
        } else {
            startMicrophone()
        }
    }

    /// Checks permission, then listens.
    func startMicrophone() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            startListening()
        case .notDetermined:
            stopInput()
            status = .requestingPermission
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if granted { self.startListening() } else { self.status = .denied }
                }
            }
        default:
            stopInput()
            status = .denied
        }
    }

    /// Stops capture and invalidates the session so nothing stale keeps animating.
    private func stopInput() {
        audio.stop()
        activeSession = -1
        clearLive()
    }

    func startListening() {
        let id = inputDeviceUID.flatMap { uid in devices.first { $0.uid == uid }?.id }
        do {
            activeSession = try audio.start(deviceID: id)
            status = .listening
        } catch {
            activeSession = -1
            status = .failed(error.localizedDescription)
        }
        clearLive()
    }

    func startDemo() {
        activeSession = audio.startDemo(referenceA4: referenceA4, range: instrument.concertRange)
        status = .demo
        clearLive()
    }

    func toggleDemo() {
        if status == .demo { startMicrophone() } else { startDemo() }
    }

    func refreshDevices() {
        devices = AudioDevices.inputs()
    }

    var currentDeviceName: String {
        if status == .demo { return "Demo performance" }
        if let uid = inputDeviceUID, let d = devices.first(where: { $0.uid == uid }) { return d.name }
        if let id = AudioDevices.defaultInputID(), let d = devices.first(where: { $0.id == id }) { return d.name }
        return "System default"
    }

    func resetTendencies() {
        liveTendencies.reset()
        tendencies = liveTendencies
    }

    /// Saves the last 5 s of raw input to ~/Downloads and reveals it, for diagnosing misreads.
    func saveDiagnosticClip() {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        let url = downloads.appendingPathComponent("Tuner diagnostic \(stamp).wav")
        do {
            try audio.saveDiagnosticClip(to: url)
            NSWorkspace.shared.activateFileViewerSelecting([url])
            show(notice: "Saved diagnostic clip to Downloads")
        } catch {
            show(notice: "Couldn't save diagnostic clip: \(error.localizedDescription)")
        }
    }

    private func show(notice text: String) {
        notice = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if self?.notice == text { self?.notice = nil }
        }
    }

    func shutdown() {
        audio.stop()
        drone.shutdown()
    }

    // MARK: Frames

    private func clearLive() {
        stabilizer.reset()
        reading = nil
        trail.removeAll()
        levelDB = -160
    }

    func ingest(_ frame: AnalysisFrame) {
        guard frame.session == activeSession else { return }
        levelDB = frame.levelDB
        let fresh = frame.estimate.map {
            $0.clarity >= stabilizer.minClarity && $0.levelDB >= stabilizer.minLevelDB
        } ?? false
        reading = stabilizer.ingest(frame.estimate, at: frame.time)

        if fresh, let r = reading {
            trail.append(TrailPoint(time: frame.time, midi: r.midi, cents: r.cents))
            // Skip the attack; record only settled, clear tone.
            if r.heldFor > 0.35, r.clarity > 0.9 {
                liveTendencies.record(midi: r.midi, cents: r.cents)
            }
        }
        if frame.time - lastTendencyPublish > 0.25 {
            lastTendencyPublish = frame.time
            if tendencies != liveTendencies { tendencies = liveTendencies }
        }
        if let first = trail.first, frame.time - first.time > trailSpan + 1 {
            trail.removeAll { frame.time - $0.time > trailSpan + 0.5 }
        }
    }

    private func updateDrone() {
        let f = PitchMath(referenceA4: referenceA4).frequency(forMidi: Double(droneMidi))
        drone.set(frequency: f, volume: droneVolume, on: droneOn)
    }

    // MARK: Snapshot support

    /// Fills the model with a plausible mid-practice state for rendering previews.
    func loadPreviewState(now: Double) {
        status = .demo
        reading = TunerReading(midi: 62, cents: -11.6, frequency: 289.8, clarity: 0.97, heldFor: 2.1, steadiness: 1.8)
        levelDB = -18
        var pts: [TrailPoint] = []
        var t = now - trailSpan
        let notes: [(Int, Double)] = [(58, -1), (60, -8), (62, -12)]
        for (i, (midi, offset)) in notes.enumerated() {
            let end = now - trailSpan + Double(i + 1) * (trailSpan / 3) - 0.4
            var k = 0.0
            while t < end {
                let c = offset + (offset >= 0 ? -22 : 22) * exp(-k * 3) + 2 * sin(k * 4.4)
                pts.append(TrailPoint(time: t, midi: midi, cents: c))
                t += 0.021; k += 0.021
            }
            t += 0.4
        }
        trail = pts
        let samples: [(Int, Double)] = [(46, 2), (53, 3), (58, -1), (60, -8), (62, -12), (65, 4), (70, 1), (42, 15), (66, 7), (50, -3), (48, 2), (55, -4)]
        for (m, c) in samples { for j in 0..<40 { liveTendencies.record(midi: m, cents: c + sin(Double(j)) * 2) } }
        tendencies = liveTendencies
    }
}
