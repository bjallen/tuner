import Foundation
import Testing
@testable import TunerCore

/// Deterministic PRNG so failures are reproducible.
struct SplitMix: RandomNumberGenerator {
    var s: UInt64
    init(_ s: UInt64) { self.s = s }
    mutating func next() -> UInt64 {
        s &+= 0x9E37_79B9_7F4A_7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// A brass tone as a mic in a room hears it: random harmonic phases with slow drift,
/// breath noise, and a diffuse decaying reverb tail.
func roomTone(_ f: Double, harmonics h: [Double], count n: Int, sampleRate sr: Double = 48_000, noise: Double, seed: UInt64) -> [Float] {
    var g = SplitMix(seed)
    let phases = h.map { _ in Double.random(in: 0...(2 * .pi), using: &g) }
    let drift = h.map { _ in Double.random(in: -3...3, using: &g) }
    var out = [Float](repeating: 0, count: n)
    for i in 0..<n {
        let t = Double(i) / sr
        var s = 0.0
        for (k, a) in h.enumerated() { s += a * sin(2 * .pi * f * Double(k + 1) * t + phases[k] + drift[k] * t) }
        s += noise * Double.random(in: -1...1, using: &g)
        out[i] = Float(s * 0.1)
    }
    let dry = out
    for _ in 0..<300 {
        let d = Int.random(in: 240...5760, using: &g)
        let a = Float(Double.random(in: -1...1, using: &g) * 0.12 * exp(-Double(d) / sr / 0.087))
        if d < n { for i in d..<n { out[i] += a * dry[i - d] } }
    }
    return out
}

@Suite("Realistic signals")
struct RealisticSignalTests {
    /// Close-miked euphonium: 3rd harmonic dominant, weak fundamental.
    static let thirdHeavy: [Double] = [0.1, 0.4, 1.0, 0.8, 0.5, 0.3, 0.2]
    /// Even weaker fundamental — the spectrum that locks unguarded YIN onto the 3rd harmonic.
    static let thirdDominant: [Double] = [0.05, 0.3, 1.0, 0.6, 0.3]

    @Test("Concert B♭ with a dominant 3rd harmonic is not read as F (regression)",
          arguments: [58.27, 87.31, 116.54, 174.61, 233.08])
    func noThirdHarmonicLock(f: Double) throws {
        for seed in UInt64(0)..<8 {
            for (noise, spectrum) in [(0.0, Self.thirdHeavy), (0.2, Self.thirdHeavy), (0.0, Self.thirdDominant), (0.2, Self.thirdDominant)] {
                let d = PitchDetector(sampleRate: 48_000)
                let s = roomTone(f, harmonics: spectrum, count: d.bufferSize + 4000, noise: noise, seed: seed)
                let e = try #require(d.analyze(s))
                let cents = 1200 * log2(e.frequency / f)
                #expect(abs(cents) < 15, "f=\(f) seed=\(seed) noise=\(noise) read ×\(e.frequency / f)")
            }
        }
    }

    @Test("Same scenario without the guard does misread (proves the test bites)")
    func guardIsLoadBearing() {
        var wrong = 0
        for seed in UInt64(0)..<8 {
            let d = PitchDetector(sampleRate: 48_000)
            d.harmonicGuard = false
            let s = roomTone(58.27, harmonics: Self.thirdDominant, count: d.bufferSize + 4000, noise: 0, seed: seed)
            if let e = d.analyze(s), abs(1200 * log2(e.frequency / 58.27)) > 50 { wrong += 1 }
        }
        #expect(wrong > 0)
    }

    @Test("Noisy high notes don't fall to a sub-octave", arguments: [466.16, 932.33])
    func noisyHighNotes(f: Double) throws {
        for seed in UInt64(0)..<6 {
            let d = PitchDetector(sampleRate: 48_000)
            let s = roomTone(f, harmonics: ToneSynth.brassHarmonics, count: d.bufferSize + 4000, noise: 0.25, seed: seed)
            guard let e = d.analyze(s), e.clarity >= 0.8 else { continue }
            #expect(abs(1200 * log2(e.frequency / f)) < 15, "f=\(f) seed=\(seed) read ×\(e.frequency / f)")
        }
    }
}

@Suite("Range edges")
struct RangeEdgeTests {
    func read(_ f: Double) -> PitchEstimate? {
        let d = PitchDetector(sampleRate: 48_000)
        var p = 0.0
        return d.analyze(ToneSynth.render(frequency: f, sampleRate: 48_000, count: d.bufferSize, harmonics: [1], phase: &p))
    }

    @Test func highFIsAccurate() throws {
        let e = try #require(read(1396.9)) // F6
        #expect(abs(1200 * log2(e.frequency / 1396.9)) < 2)
    }

    @Test func belowRangeIsRejectedNotPinned() {
        #expect(read(26) == nil)
    }
}
