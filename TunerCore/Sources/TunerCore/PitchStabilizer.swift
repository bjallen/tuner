import Foundation

/// A stabilised tuner reading derived from a stream of raw estimates.
public struct TunerReading: Sendable, Equatable {
    /// Concert-pitch MIDI note the player is aiming for.
    public var midi: Int
    /// Deviation from that note in cents (smoothed).
    public var cents: Double
    /// Smoothed frequency in Hz.
    public var frequency: Double
    public var clarity: Double
    /// Seconds the current note has been held continuously.
    public var heldFor: Double
    /// Standard deviation of cents over the recent held period, once enough data exists.
    public var steadiness: Double?

    public init(midi: Int, cents: Double, frequency: Double, clarity: Double, heldFor: Double, steadiness: Double?) {
        self.midi = midi
        self.cents = cents
        self.frequency = frequency
        self.clarity = clarity
        self.heldFor = heldFor
        self.steadiness = steadiness
    }
}

/// Turns raw, jittery pitch estimates into a readable tuner display:
/// median-filters frequency, applies note hysteresis so the note name doesn't flicker
/// at ±50¢, smooths cents, and tracks how long and how steadily a note is held.
public struct PitchStabilizer: Sendable {
    public var math: PitchMath
    /// Minimum clarity to accept an estimate.
    public var minClarity: Double = 0.8
    /// Minimum level (dBFS) to accept an estimate.
    public var minLevelDB: Double = -55
    /// How far past ±50¢ the pitch must move before switching notes.
    public var hysteresisCents: Double = 12
    /// After this long without a valid estimate, the reading is cleared.
    public var dropoutSeconds: Double = 0.25
    /// Exponential smoothing factor for displayed cents (0 = frozen, 1 = raw).
    public var smoothing: Double = 0.35
    /// Consecutive frames that must agree on a different note before switching to it,
    /// so a single octave-error frame can't hijack a held note.
    public var switchConfirmationFrames = 3

    private var recentFrequencies: [Double] = []
    private var current: TunerReading?
    private var noteStart: Double = 0
    private var lastValidTime: Double = -.infinity
    private var heldCents: [(t: Double, c: Double)] = []
    private var pendingNote: (midi: Int, count: Int)?

    public init(math: PitchMath = PitchMath()) {
        self.math = math
    }

    public mutating func reset() {
        recentFrequencies.removeAll()
        current = nil
        heldCents.removeAll()
        pendingNote = nil
        lastValidTime = -.infinity
    }

    /// Feed one estimate (or nil for silence) at time `t` seconds. Returns the current reading.
    @discardableResult
    public mutating func ingest(_ estimate: PitchEstimate?, at t: Double) -> TunerReading? {
        guard let e = estimate, e.clarity >= minClarity, e.levelDB >= minLevelDB, e.frequency > 0 else {
            if t - lastValidTime > dropoutSeconds { reset() }
            return current
        }
        // A long silence with no frames at all still ends the previous note.
        if t - lastValidTime > dropoutSeconds { reset() }

        lastValidTime = t

        if var reading = current {
            let rawCents = (math.midi(forFrequency: e.frequency) - Double(reading.midi)) * 100
            if abs(rawCents) > 50 + hysteresisCents {
                // Possible new note: require a few agreeing frames before switching.
                let candidate = Int(math.midi(forFrequency: e.frequency).rounded())
                let count = pendingNote?.midi == candidate ? pendingNote!.count + 1 : 1
                pendingNote = (candidate, count)
                if count >= switchConfirmationFrames {
                    recentFrequencies = [e.frequency]
                    startNote(candidate, fractionalMidi: math.midi(forFrequency: e.frequency), f: e.frequency, clarity: e.clarity, t: t)
                }
                return current
            }
            pendingNote = nil
            recentFrequencies.append(e.frequency)
            if recentFrequencies.count > 5 { recentFrequencies.removeFirst() }
            let f = Self.median(recentFrequencies)
            let fractionalMidi = math.midi(forFrequency: f)
            let centsFromCurrent = (fractionalMidi - Double(reading.midi)) * 100
            do {
                reading.cents += smoothing * (centsFromCurrent - reading.cents)
                reading.frequency = f
                reading.clarity = e.clarity
                reading.heldFor = t - noteStart
                heldCents.append((t, centsFromCurrent))
                heldCents.removeAll { t - $0.t > 1.5 }
                reading.steadiness = heldCents.count >= 8 && reading.heldFor > 0.6 ? Self.stddev(heldCents.map(\.c)) : nil
                current = reading
            }
        } else {
            recentFrequencies = [e.frequency]
            let m = math.midi(forFrequency: e.frequency)
            startNote(Int(m.rounded()), fractionalMidi: m, f: e.frequency, clarity: e.clarity, t: t)
        }
        return current
    }

    static func median(_ xs: [Double]) -> Double {
        let s = xs.sorted()
        return s.count.isMultiple(of: 2) ? (s[s.count / 2 - 1] + s[s.count / 2]) / 2 : s[s.count / 2]
    }

    private mutating func startNote(_ midi: Int, fractionalMidi: Double, f: Double, clarity: Double, t: Double) {
        let cents = (fractionalMidi - Double(midi)) * 100
        noteStart = t
        heldCents = [(t, cents)]
        current = TunerReading(midi: midi, cents: cents, frequency: f, clarity: clarity, heldFor: 0, steadiness: nil)
    }

    static func stddev(_ xs: [Double]) -> Double {
        guard xs.count > 1 else { return 0 }
        let mean = xs.reduce(0, +) / Double(xs.count)
        let v = xs.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(xs.count - 1)
        return sqrt(v)
    }
}
