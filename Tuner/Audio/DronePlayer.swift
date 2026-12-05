import AVFoundation
import Foundation

/// A soft, organ-like reference drone. Uses its own engine so output never
/// disturbs the input graph.
final class DronePlayer: @unchecked Sendable {
    /// Shared with the render thread. Plain Double reads/writes of target values are
    /// benign races here — the render loop only ever glides toward them.
    private final class State: @unchecked Sendable {
        var targetFrequency = 116.54
        var targetAmplitude = 0.0
        var frequency = 116.54
        var amplitude = 0.0
        var phase = 0.0
    }

    private let state = State()
    private var engine: AVAudioEngine?
    private var configObserver: NSObjectProtocol?

    var isRunning: Bool { engine?.isRunning == true }

    func set(frequency: Double, volume: Double, on: Bool) {
        state.targetFrequency = frequency
        state.targetAmplitude = on ? max(0, min(1, volume)) * 0.35 : 0
        if on, engine == nil { try? start() }
    }

    private func start() throws {
        let engine = AVAudioEngine()
        let sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard sampleRate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
        let state = self.state
        state.frequency = state.targetFrequency

        let source = AVAudioSourceNode(format: format) { _, _, frameCount, bufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard let out = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let glide = 1 - exp(-1 / (0.03 * sampleRate))   // ~30 ms parameter smoothing
            for i in 0..<Int(frameCount) {
                state.frequency += (state.targetFrequency - state.frequency) * glide
                state.amplitude += (state.targetAmplitude - state.amplitude) * glide
                let p = state.phase
                let s = sin(p) + 0.45 * sin(2 * p) + 0.2 * sin(3 * p) + 0.08 * sin(4 * p)
                out[i] = Float(state.amplitude * s / 1.73)
                state.phase += 2 * .pi * state.frequency / sampleRate
                if state.phase > 2 * .pi { state.phase -= 2 * .pi }
            }
            for b in buffers.dropFirst() {
                b.mData?.copyMemory(from: out, byteCount: Int(b.mDataByteSize))
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        try engine.start()
        self.engine = engine
        // Output device changed (headphones plugged in, etc.): the engine stops, so rebuild it.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            let wasOn = self.state.targetAmplitude > 0
            self.teardown()
            if wasOn { try? self.start() }
        }
    }

    private func teardown() {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        engine?.stop()
        engine = nil
    }

    func shutdown() {
        teardown()
        state.amplitude = 0
        state.targetAmplitude = 0
    }
}
