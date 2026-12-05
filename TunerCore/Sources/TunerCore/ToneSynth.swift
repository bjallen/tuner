import Foundation

/// Generates test / demo tones with a brass-like harmonic spectrum.
public enum ToneSynth {
    /// Relative harmonic amplitudes loosely modelled on a mezzo-forte euphonium tone
    /// (warm, strong 2nd–3rd harmonics, gently rolling off).
    public static let brassHarmonics: [Double] = [1.0, 0.9, 0.7, 0.45, 0.3, 0.18, 0.1, 0.06]

    public static func render(
        frequency: Double,
        sampleRate: Double,
        count: Int,
        harmonics: [Double] = brassHarmonics,
        amplitude: Double = 0.3,
        phase: inout Double,
        noise: Double = 0
    ) -> [Float] {
        var out = [Float](repeating: 0, count: count)
        let norm = harmonics.reduce(0, +)
        let step = 2 * Double.pi * frequency / sampleRate
        var rng = SystemRandomNumberGenerator()
        for i in 0..<count {
            var s = 0.0
            for (k, a) in harmonics.enumerated() where a > 0 {
                s += a * sin(Double(k + 1) * phase)
            }
            if noise > 0 { s += noise * Double.random(in: -1...1, using: &rng) * norm }
            out[i] = Float(amplitude * s / norm)
            phase += step
            if phase > 2 * Double.pi * 1000 { phase = phase.truncatingRemainder(dividingBy: 2 * Double.pi) }
        }
        return out
    }
}
