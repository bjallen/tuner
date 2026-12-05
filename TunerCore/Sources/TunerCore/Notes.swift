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

/// How notes are named on screen.
public enum Transposition: String, CaseIterable, Sendable, Identifiable {
    /// Bass clef / concert pitch — how most euphonium parts are written.
    case concert
    /// Treble-clef B♭ parts (brass-band style): written a major ninth above concert.
    case trebleClefBb

    public var id: String { rawValue }

    /// Semitones to add to concert pitch to get the written note.
    public var semitones: Int {
        switch self {
        case .concert: 0
        case .trebleClefBb: 14
        }
    }

    public var label: String {
        switch self {
        case .concert: "Concert (bass clef)"
        case .trebleClefBb: "Treble clef B♭"
        }
    }

    public var shortLabel: String {
        switch self {
        case .concert: "Concert"
        case .trebleClefBb: "T.C. B♭"
        }
    }
}

public struct NoteName: Sendable, Equatable {
    public var letter: String       // "B"
    public var accidental: String   // "♭", "♯" or ""
    public var octave: Int

    public var text: String { "\(letter)\(accidental)\(octave)" }
    public var pitchClass: String { "\(letter)\(accidental)" }

    /// Names using the spellings brass players expect (B♭, E♭, A♭ but F♯, C♯).
    public init(midi: Int) {
        let names: [(String, String)] = [
            ("C", ""), ("C", "♯"), ("D", ""), ("E", "♭"), ("E", ""), ("F", ""),
            ("F", "♯"), ("G", ""), ("A", "♭"), ("A", ""), ("B", "♭"), ("B", ""),
        ]
        let pc = ((midi % 12) + 12) % 12
        letter = names[pc].0
        accidental = names[pc].1
        octave = Int(floor(Double(midi) / 12)) - 1
    }

    public var isNatural: Bool { accidental.isEmpty }
}
