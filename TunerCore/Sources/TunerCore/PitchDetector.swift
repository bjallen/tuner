import Accelerate
import Foundation

/// Result of analysing one window of audio.
public struct PitchEstimate: Sendable, Equatable {
    /// Fundamental frequency in Hz.
    public var frequency: Double
    /// 0...1 — how periodic the signal is (1 − YIN aperiodicity). Brass tones are typically > 0.9.
    public var clarity: Double
    /// RMS level of the window in dBFS.
    public var levelDB: Double

    public init(frequency: Double, clarity: Double, levelDB: Double) {
        self.frequency = frequency
        self.clarity = clarity
        self.levelDB = levelDB
    }
}

/// YIN fundamental-frequency estimator (de Cheveigné & Kawahara, 2002), vectorised with vDSP.
///
/// Tuned for low brass: the default range reaches down to ~30 Hz so euphonium pedal tones
/// (B♭1 ≈ 58 Hz and below) are measurable, and YIN's "first dip under threshold" rule
/// resists the octave-down errors that harmonic-rich brass spectra provoke in plain autocorrelation.
public final class PitchDetector {
    public let sampleRate: Double
    public let windowSize: Int
    public let minFrequency: Double
    public let maxFrequency: Double
    public var threshold: Double
    /// Correct upper-harmonic locks (see `correctHarmonicLock`). Exposed for testing.
    public var harmonicGuard = true

    /// Number of samples `analyze` expects (integration window + max lag).
    public var bufferSize: Int { windowSize + tauMax + 2 }

    private let tauMin: Int
    private let tauMax: Int
    private var diff: [Double]
    private var cmnd: [Double]

    public init(
        sampleRate: Double,
        windowSize: Int = 2048,
        minFrequency: Double = 30,
        maxFrequency: Double = 1400,
        threshold: Double = 0.15
    ) {
        precondition(sampleRate > 0 && windowSize > 0 && minFrequency > 0 && maxFrequency > minFrequency)
        self.sampleRate = sampleRate
        self.windowSize = windowSize
        self.minFrequency = minFrequency
        self.maxFrequency = maxFrequency
        self.threshold = threshold
        // One lag of margin each side so in-range pitches are true interior minima (interpolable).
        self.tauMin = max(2, Int(floor(sampleRate / maxFrequency)) - 1)
        self.tauMax = Int(ceil(sampleRate / minFrequency)) + 1
        self.diff = [Double](repeating: 0, count: tauMax + 2)
        self.cmnd = [Double](repeating: 1, count: tauMax + 2)
    }

    /// Analyse the most recent `bufferSize` samples of `samples`.
    /// Returns nil when there are too few samples, the signal is silent, or no periodicity is found.
    public func analyze(_ samples: [Float]) -> PitchEstimate? {
        guard samples.count >= bufferSize else { return nil }
        return samples.withUnsafeBufferPointer { all in
            let base = all.baseAddress! + (all.count - bufferSize)
            return analyze(base)
        }
    }

    private func analyze(_ x: UnsafePointer<Float>) -> PitchEstimate? {
        let w = windowSize

        // Level of the integration window.
        var meanSquare: Float = 0
        vDSP_measqv(x, 1, &meanSquare, vDSP_Length(w))
        let rms = sqrt(Double(meanSquare))
        let levelDB = rms > 0 ? 20 * log10(rms) : -160
        guard rms > 1e-5 else { return nil }

        // d(τ) = E(0) + E(τ) − 2·r(τ), with E(τ) a sliding energy and r(τ) a vDSP dot product.
        let e0 = Double(meanSquare) * Double(w)
        var eTau = e0
        diff[0] = 0
        for tau in 1...(tauMax + 1) {
            let leaving = Double(x[tau - 1]), entering = Double(x[tau - 1 + w])
            eTau += entering * entering - leaving * leaving
            var r: Float = 0
            vDSP_dotpr(x, 1, x + tau, 1, &r, vDSP_Length(w))
            diff[tau] = max(0, e0 + eTau - 2 * Double(r))
        }

        // Cumulative-mean-normalised difference.
        cmnd[0] = 1
        var running = 0.0
        for tau in 1...(tauMax + 1) {
            running += diff[tau]
            cmnd[tau] = running > 0 ? diff[tau] * Double(tau) / running : 1
        }

        // First dip below the threshold, walked down to its local minimum.
        var best = -1
        var tau = tauMin
        while tau <= tauMax {
            if cmnd[tau] < threshold {
                while tau + 1 <= tauMax, cmnd[tau + 1] < cmnd[tau] { tau += 1 }
                best = tau
                break
            }
            tau += 1
        }
        // Fallback for noisy input (no dip under the threshold): the global minimum.
        // Noise makes the dips at T, 2T, 3T… nearly equal, so the global minimum lands on a
        // random multiple; walk it back down to the shortest period in its family.
        if best < 0 {
            var minVal = Double.infinity
            for t in tauMin...tauMax where cmnd[t] < minVal {
                minVal = cmnd[t]; best = t
            }
            guard best > 0, minVal < 0.4 else { return nil }
            if harmonicGuard { best = shortestPeriodInFamily(best) }
        }

        if harmonicGuard { best = correctHarmonicLock(best, energy: 2 * e0) }

        // A minimum on the edge of the search range isn't a real dip — the pitch is out of range.
        guard best > tauMin, best < tauMax else { return nil }

        // Parabolic interpolation on the raw difference function for sub-sample lag.
        let a = diff[best - 1], b = diff[best], c = diff[best + 1]
        let denom = a - 2 * b + c
        let shift = denom > 0 ? 0.5 * (a - c) / denom : 0
        let refined = Double(best) + max(-0.5, min(0.5, shift))

        let frequency = sampleRate / refined
        guard frequency >= minFrequency * 0.97, frequency <= maxFrequency * 1.03 else { return nil }
        let clarity = max(0, min(1, 1 - cmnd[best]))
        return PitchEstimate(frequency: frequency, clarity: clarity, levelDB: levelDB)
    }

    /// Depth at the bottom of the parabola through the dip at `t`. High pitches have periods far
    /// from whole samples, so the raw sample at the nearest lag can sit well above the true minimum
    /// while a multiple that happens to land on a whole sample looks much deeper.
    private func dipDepth(_ start: Int) -> Double {
        // Settle on the raw difference function's own local minimum (a CMND minimum can sit a
        // sample or two away), then take the parabola's bottom within ±½ sample of it.
        var t = start
        for _ in 0..<3 {
            if t > 1, diff[t - 1] < diff[t] { t -= 1 } else if t + 2 < diff.count, diff[t + 1] < diff[t] { t += 1 } else { break }
        }
        guard t > 0, t + 1 < diff.count else { return diff[t] }
        let a = diff[t - 1], b = diff[t], c = diff[t + 1]
        let denom = a - 2 * b + c
        guard denom > 0 else { return b }
        let shift = max(-0.5, min(0.5, 0.5 * (a - c) / denom))
        // Value of the fitted parabola at the clamped shift.
        return max(0, b + 0.5 * (c - a) * shift + 0.5 * denom * shift * shift)
    }

    /// Of `candidate`'s sub-multiples (candidate/2 … /5), the shortest whose raw-difference dip is
    /// about as deep as the candidate's. Raw difference is used because CMND favours long lags.
    private func shortestPeriodInFamily(_ candidate: Int) -> Int {
        for m in stride(from: 5, through: 2, by: -1) {
            let target = Int((Double(candidate) / Double(m)).rounded())
            let reach = max(2, target / 30)
            guard target - reach > tauMin else { continue }
            var loc = target - reach
            for t in (target - reach)...(target + reach) where diff[t] < diff[loc] { loc = t }
            if dipDepth(loc) <= dipDepth(candidate) * 1.25, cmnd[loc] < 0.5 { return loc }
        }
        return candidate
    }

    /// Guards against YIN locking onto a strong upper harmonic.
    ///
    /// Close-miked brass often has a 3rd harmonic louder than the fundamental (B♭2's 3rd
    /// harmonic is F4, right in the bell's resonance). That makes a dip at period/3 that can
    /// sneak under the threshold before the true period's dip, so concert B♭ reads as F.
    /// A real fundamental's dip is the deepest of its family: the dips at 2×, 3× … of the
    /// true period are about equally deep, never much deeper. So if some multiple of the
    /// candidate is clearly deeper, the candidate was a harmonic: move to the shortest such period.
    /// Ascending so the first qualifying entry is the shortest period.
    private static let lockRatios: [Double] = [5.0 / 4, 4.0 / 3, 3.0 / 2, 5.0 / 3, 2, 5.0 / 2, 3, 4, 5, 6]

    private func correctHarmonicLock(_ candidate: Int, energy: Double) -> Int {
        // Deepest dip near each multiple of the candidate that fits in range. A lock onto the
        // k-th harmonic lands at j/k of the true period, so rational ratios k/j are needed too
        // (e.g. 2T/3 — two cycles of the 3rd harmonic — needs ×3/2 to reach T).
        var family: [(ratio: Double, tau: Int)] = []
        for ratio in Self.lockRatios {
            let target = Int((Double(candidate) * ratio).rounded())
            let reach = max(2, target / 30)  // ±3%: interpolation slop and slight inharmonicity
            guard target + reach < tauMax else { continue }
            var loc = target - reach
            for t in (target - reach)...(target + reach) where diff[t] < diff[loc] { loc = t }
            family.append((ratio, loc))
        }
        // Multiples clearly deeper than the candidate mean the candidate was a harmonic.
        let base = dipDepth(candidate)
        let deeper = family.filter { dipDepth($0.tau) < base * 0.5 && base - dipDepth($0.tau) > 0.03 * energy }
        guard let deepest = deeper.map({ dipDepth($0.tau) }).min() else { return candidate }
        // The true period is the shortest of those that are about as deep as the deepest
        // (2T, 3T… repeat T's dip, so prefer the smallest ratio).
        return deeper.first { dipDepth($0.tau) <= deepest * 1.25 + 0.005 * energy }!.tau
    }
}
