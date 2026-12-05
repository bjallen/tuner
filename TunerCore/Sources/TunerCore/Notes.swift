import Foundation

/// Equal-tempered pitch math relative to an adjustable A4 reference.
public struct PitchMath: Sendable, Equatable {
    public var referenceA4: Double

    public init(referenceA4: Double = 440) {
        self.referenceA4 = referenceA4
    }

    /// Fractional MIDI note number (A4 = 69.0).
    public func midi(forFrequency f: Double) -> Double {
        69 + 12 * log2(f / referenceA4)
    }

    public func frequency(forMidi m: Double) -> Double {
        referenceA4 * pow(2, (m - 69) / 12)
    }

    /// Nearest equal-tempered note and the deviation from it in cents (−50..<+50).
    public func nearest(frequency f: Double) -> (midi: Int, cents: Double) {
        let m = midi(forFrequency: f)
        let n = Int((m).rounded())
        return (n, (m - Double(n)) * 100)
    }
}

public struct NoteName: Sendable, Equatable {
    public var letter: String       // "B"
    public var accidental: String   // "♭", "♯" or ""
    public var octave: Int

    public var text: String { "\(letter)\(accidental)\(octave)" }
    public var pitchClass: String { "\(letter)\(accidental)" }

    /// Names using the spellings players expect: concert parts favour flats (B♭, E♭, A♭ but F♯, C♯);
    /// written parts for transposing instruments sit in sharper keys, so `sharps` spells G♯ not A♭.
    public init(midi: Int, sharps: Bool = false) {
        let names: [(String, String)] = [
            ("C", ""), ("C", "♯"), ("D", ""), ("E", "♭"), ("E", ""), ("F", ""),
            ("F", "♯"), ("G", ""), ("A", "♭"), ("A", ""), ("B", "♭"), ("B", ""),
        ]
        let pc = ((midi % 12) + 12) % 12
        if sharps, pc == 8 {
            letter = "G"; accidental = "♯"
        } else {
            letter = names[pc].0
            accidental = names[pc].1
        }
        octave = Int(floor(Double(midi) / 12)) - 1
    }

    public var isNatural: Bool { accidental.isEmpty }
}
