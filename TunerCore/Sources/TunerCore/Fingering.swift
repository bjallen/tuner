import Foundation

public enum ValveSystem: String, CaseIterable, Sendable, Identifiable {
    case fourValveCompensating
    case fourValve
    case threeValve

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .fourValveCompensating: "4-valve compensating"
        case .fourValve: "4-valve"
        case .threeValve: "3-valve"
        }
    }

    public var valveCount: Int { self == .threeValve ? 3 : 4 }
}

/// A suggested euphonium fingering for a concert pitch, with the textbook intonation tendency
/// that fingering carries on a B♭ instrument.
public struct Fingering: Sendable, Equatable {
    /// Valves pressed, e.g. [1, 2]. Empty = open.
    public var valves: [Int]
    /// A common alternate (e.g. 3 for 1-2, 1-3 for 4), if any.
    public var alternate: [Int]?
    /// Harmonic (partial) the note sits on; 1 = pedal.
    public var partial: Int
    /// Expected deviation from equal temperament in cents (negative = flat).
    public var tendencyCents: Double
    /// Short human explanation of the tendency, or nil if it's negligible.
    public var tendencyNote: String?

    public var label: String { valves.isEmpty ? "Open" : valves.map(String.init).joined(separator: "‑") }
}

public enum EuphoniumFingering {
    /// Pedal B♭1 — the fundamental of the open horn.
    public static let fundamentalMidi = 34
    /// Practical range covered by the tendency map: pedal B♭1 … B♭5.
    public static let rangeMidi = 34...82

    /// Partials used for standard fingerings. 7, 9, 11, 13–15 are skipped as is conventional
    /// (the 7th is badly flat; the others are poorly slotted on most horns).
    static let usablePartials = [1, 2, 3, 4, 5, 6, 8, 10, 12, 16]

    /// Extension of tubing added by each valve, as a fraction of open length, assuming each
    /// valve slide is tuned so that valve *alone* gives a perfect equal-tempered interval.
    static func extensionFraction(_ valve: Int) -> Double {
        let semis: Double = switch valve {
        case 1: 2
        case 2: 1
        case 3: 3
        case 4: 5
        default: 0
        }
        return pow(2, semis / 12) - 1
    }

    /// Valve combinations by how many semitones they lower, in order of preference.
    static func combinations(lowering d: Int, system: ValveSystem) -> [[Int]] {
        switch (d, system.valveCount) {
        case (0, _): [[]]
        case (1, _): [[2]]
        case (2, _): [[1]]
        case (3, _): [[1, 2], [3]]
        case (4, _): [[2, 3]]
        case (5, 4): [[4], [1, 3]]
        case (5, 3): [[1, 3]]
        case (6, 4): [[2, 4], [1, 2, 3]]
        case (6, 3): [[1, 2, 3]]
        case (7, 4): [[1, 4]]
        case (8, 4): [[1, 2, 4], [3, 4]]
        case (9, 4): [[2, 3, 4]]
        case (10, 4): [[1, 3, 4]]
        case (11, 4): [[1, 2, 3, 4]]
        default: []
        }
    }

    /// Cents by which a valve combination plays sharp of equal temperament
    /// (sum of slide extensions is shorter than the combined interval requires).
    static func combinationSharpness(_ valves: [Int], lowering d: Int, system: ValveSystem) -> Double {
        guard valves.count > 1 else { return 0 }
        if system == .fourValveCompensating, valves.contains(4) { return 0 } // compensating loops fix these
        let ext = valves.reduce(0) { $0 + extensionFraction($1) }
        let actual = 1200 * log2(1 + ext)
        return Double(d) * 100 - actual
    }

    /// Deviation of harmonic `n` from the nearest equal-tempered pitch, in cents.
    static func partialDeviation(_ n: Int) -> Double {
        let cents = 1200 * log2(Double(n))
        return cents - 100 * (cents / 100).rounded()
    }

    static func ordinal(_ n: Int) -> String {
        let suffix = switch n % 100 {
        case 11, 12, 13: "th"
        default: switch n % 10 { case 1: "st"; case 2: "nd"; case 3: "rd"; default: "th" }
        }
        return "\(n)\(suffix)"
    }

    /// Suggested fingering for a concert-pitch MIDI note, or nil if outside the instrument's range.
    public static func fingering(forConcertMidi midi: Int, system: ValveSystem = .fourValveCompensating) -> Fingering? {
        // Pick the partial requiring the least valve lowering (the standard rule),
        // preferring higher partials on ties.
        var choice: (partial: Int, lowering: Int)?
        for n in usablePartials {
            let partialMidi = fundamentalMidi + Int((12 * log2(Double(n))).rounded())
            let d = partialMidi - midi
            guard d >= 0, !combinations(lowering: d, system: system).isEmpty else { continue }
            // Above the 2nd partial, avoid long combinations; the next partial down is better.
            if n >= 3, d > 6 { continue }
            if choice == nil || d <= choice!.lowering { choice = (n, d) }
        }
        guard let (partial, lowering) = choice else { return nil }
        let combos = combinations(lowering: lowering, system: system)
        let primary = combos[0]

        let harmonic = partialDeviation(partial)
        let valveSharp = combinationSharpness(primary, lowering: lowering, system: system)
        let tendency = harmonic + valveSharp
        // Well past half a semitone the fingering isn't a real option (non-compensating low register):
        // the note has to be faked or lipped far down, so don't present it as a fingering.
        guard abs(tendency) <= 60 else { return nil }

        var reasons: [String] = []
        if abs(harmonic) >= 5 {
            reasons.append("\(ordinal(partial)) partial runs \(abs(Int(harmonic.rounded())))¢ \(harmonic < 0 ? "flat" : "sharp")")
        }
        if valveSharp >= 5 {
            reasons.append("\(primary.map(String.init).joined(separator: "‑")) combination runs ~\(Int(valveSharp.rounded()))¢ sharp")
        }

        return Fingering(
            valves: primary,
            alternate: combos.count > 1 ? combos[1] : nil,
            partial: partial,
            tendencyCents: tendency,
            tendencyNote: reasons.isEmpty ? nil : reasons.joined(separator: " · ")
        )
    }
}
