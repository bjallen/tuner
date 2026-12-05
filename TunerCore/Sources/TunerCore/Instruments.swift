import Foundation

// MARK: - Notation

/// How note names are shown: concert pitch, or as written for a transposing instrument.
public struct Notation: Sendable, Hashable, Identifiable {
    public let id: String
    public let label: String
    public let shortLabel: String
    /// Semitones added to concert pitch to get the written note.
    public let semitones: Int

    public static let concert = Notation(id: "concert", label: "Concert pitch", shortLabel: "Concert", semitones: 0)
    public static let bb = Notation(id: "bb", label: "Written in B♭", shortLabel: "B♭", semitones: 2)
    /// Brass-band treble-clef parts for euphonium/trombone: a major ninth above concert.
    public static let trebleClefBb = Notation(id: "tcbb", label: "Treble clef B♭", shortLabel: "T.C. B♭", semitones: 14)
    public static let hornF = Notation(id: "f", label: "Horn in F", shortLabel: "F", semitones: 7)

    /// The note name a player reading this notation sees for a concert pitch.
    public func name(concertMidi: Int) -> NoteName {
        NoteName(midi: concertMidi + semitones, sharps: semitones != 0)
    }
}

// MARK: - Setup

/// Physical variants of an instrument that change fingerings and tendencies.
public enum InstrumentSetup: String, CaseIterable, Sendable, Identifiable {
    case fourValveCompensating, fourValve, threeValve
    case doubleHorn, singleFHorn
    case straightTrombone, fAttachment
    case standard

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .fourValveCompensating: "4-valve compensating"
        case .fourValve: "4-valve"
        case .threeValve: "3-valve"
        case .doubleHorn: "Double horn (F/B♭)"
        case .singleFHorn: "Single F horn"
        case .straightTrombone: "Straight tenor"
        case .fAttachment: "With F attachment"
        case .standard: "Standard"
        }
    }
}

// MARK: - Fingering

/// A suggested fingering/position for a concert pitch and the textbook tendency it carries.
public struct Fingering: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// Valves pressed (empty = open); `thumb` = horn B♭-side thumb valve.
        case valves([Int], thumb: Bool)
        /// Trombone slide position 1–7; `trigger` = F-attachment trigger.
        case slide(position: Int, trigger: Bool)
        /// No fingering hint (e.g. clarinet) — `label` describes the register.
        case none
    }

    public var kind: Kind
    /// "1‑3", "T 1‑2", "4th position", "Clarion register"…
    public var label: String
    public var alternate: String?
    /// Harmonic the note sits on (brass), 1 = pedal.
    public var partial: Int?
    /// Expected deviation from equal temperament in cents (negative = flat).
    public var tendencyCents: Double
    /// Short explanation (and what to do about it), or nil if negligible.
    public var tendencyNote: String?

    /// Where the trombone slide actually sits, in B♭-side position units (1 = closed). Trigger
    /// positions sit further out than their numbers: T3 is near 4th, T4 near 5th.
    public var slideLocation: Double? {
        guard case .slide(let p, let trigger) = kind else { return nil }
        return trigger ? HarmonicSeries.triggerSlideLocation[p - 1] : Double(p)
    }

    /// Valves pressed, for valve instruments; empty otherwise.
    public var valves: [Int] {
        if case .valves(let v, _) = kind { return v }
        return []
    }
}

// MARK: - Instruments

public enum Instrument: String, CaseIterable, Sendable, Identifiable {
    case euphonium, trumpet, frenchHorn, trombone, clarinet

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .euphonium: "Euphonium"
        case .trumpet: "Trumpet"
        case .frenchHorn: "French horn"
        case .trombone: "Trombone"
        case .clarinet: "Clarinet"
        }
    }

    /// Notation options; the first is the default.
    public var notations: [Notation] {
        switch self {
        case .euphonium, .trombone: [.concert, .trebleClefBb]
        case .trumpet: [.bb, .concert]
        case .clarinet: [.bb, .concert]
        case .frenchHorn: [.hornF, .concert]
        }
    }

    /// Setup options; the first is the default.
    public var setups: [InstrumentSetup] {
        switch self {
        case .euphonium: [.fourValveCompensating, .fourValve, .threeValve]
        case .trumpet: [.standard]
        case .frenchHorn: [.doubleHorn, .singleFHorn]
        case .trombone: [.straightTrombone, .fAttachment]
        case .clarinet: [.standard]
        }
    }

    /// Practical range in concert MIDI — the span of the tendency map.
    public var concertRange: ClosedRange<Int> {
        switch self {
        case .euphonium: 34...82   // pedal B♭1 – B♭5
        case .trumpet: 52...84     // E3 – C6 (written F♯3 – D6)
        case .frenchHorn: 36...77  // C2 – F5 (written G2 – C6)
        case .trombone: 34...77    // pedal B♭1 – F5
        case .clarinet: 50...91    // D3 – G6 (written E3 – A6)
        }
    }

    /// Pitch-detector search range in Hz: a little beyond `concertRange`, including pedals/altissimo.
    public var frequencyRange: ClosedRange<Double> {
        switch self {
        case .euphonium, .trombone: 30...1500
        case .trumpet: 140...1900
        case .frenchHorn: 55...1100
        case .clarinet: 130...2100
        }
    }

    public func fingering(forConcertMidi midi: Int, setup: InstrumentSetup) -> Fingering? {
        switch self {
        case .euphonium:
            let valves = setup == .threeValve ? 3 : 4
            return HarmonicSeries.valveFingering(
                midi: midi, fundamental: 34, partials: [1, 2, 3, 4, 5, 6, 8, 10, 12, 16],
                valveCount: valves, compensating: setup == .fourValveCompensating, thumb: false,
                advice: { _ in "lip it down" })
        case .trumpet:
            return HarmonicSeries.valveFingering(
                midi: midi, fundamental: 46, partials: [2, 3, 4, 5, 6, 8, 10, 12],
                valveCount: 3, compensating: false, thumb: false, advice: Self.trumpetAdvice)
        case .frenchHorn:
            // Double horn: F side below written G♯4 (concert C♯4), B♭ side (thumb) from there up.
            let bbSide = setup == .doubleHorn && midi >= 61
            // The B♭ side's 5th partial is flat and poorly slotted, so horn charts teach written
            // G♯4 as T 2‑3 and A4 as T 1‑2 (open T as the alternate for A4).
            var f = HarmonicSeries.valveFingering(
                midi: midi, fundamental: bbSide ? 34 : 29,
                partials: bbSide ? [2, 3, 4, 6, 8, 10, 12, 16] : [2, 3, 4, 5, 6, 8, 10, 12, 16],
                valveCount: 3, compensating: false, thumb: bbSide, advice: { _ in nil })
            if bbSide, midi == 62 { f?.alternate = "T" }
            return f
        case .trombone:
            return HarmonicSeries.slidePosition(midi: midi, fAttachment: setup == .fAttachment)
        case .clarinet:
            return Self.clarinetRegister(concertMidi: midi)
        }
    }

    private static func trumpetAdvice(_ valves: [Int]) -> String? {
        if valves.contains(3) { return "extend the 3rd-valve slide" }
        if valves == [1, 2] { return "a little 1st-valve slide" }
        return nil
    }

    private static func clarinetRegister(concertMidi: Int) -> Fingering? {
        let written = concertMidi + 2
        let register: String
        switch written {
        case ..<52: return nil
        case 52...66: register = "Chalumeau register"
        case 67...70: register = "Throat tones"
        case 71...84: register = "Clarion register"
        default: register = "Altissimo register"
        }
        return Fingering(kind: .none, label: register, alternate: nil, partial: nil, tendencyCents: 0, tendencyNote: nil)
    }
}

// MARK: - Harmonic-series model for brass

enum HarmonicSeries {
    static func partialMidi(fundamental: Int, _ n: Int) -> Int {
        fundamental + Int((12 * log2(Double(n))).rounded())
    }

    /// Deviation of harmonic `n` from the nearest equal-tempered pitch, in cents.
    static func partialDeviation(_ n: Int) -> Double {
        let cents = 1200 * log2(Double(n))
        return cents - 100 * (cents / 100).rounded()
    }

    /// The standard rule: the partial needing the least lowering (ties → higher partial).
    /// `maxLowering(n)` bounds the lowering usable on partial n.
    static func choosePartial(midi: Int, fundamental: Int, partials: [Int], maxLowering: (Int) -> Int) -> (partial: Int, lowering: Int)? {
        var choice: (Int, Int)?
        for n in partials {
            let d = partialMidi(fundamental: fundamental, n) - midi
            guard d >= 0, d <= maxLowering(n) else { continue }
            if choice == nil || d <= choice!.1 { choice = (n, d) }
        }
        return choice
    }

    // MARK: Valves

    /// Valve combinations by semitones lowered, in order of preference.
    static func combinations(lowering d: Int, valveCount: Int) -> [[Int]] {
        switch (d, valveCount) {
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

    /// Tubing added by each valve as a fraction of open length, each slide tuned so the valve
    /// alone gives an equal-tempered interval.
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

    /// Cents a valve combination plays sharp (combined tubing is shorter than the interval needs).
    static func combinationSharpness(_ valves: [Int], lowering d: Int, compensating: Bool) -> Double {
        guard valves.count > 1 else { return 0 }
        if compensating, valves.contains(4) { return 0 }
        let ext = valves.reduce(0) { $0 + extensionFraction($1) }
        return Double(d) * 100 - 1200 * log2(1 + ext)
    }

    static func valveLabel(_ v: [Int]) -> String {
        v.isEmpty ? "Open" : v.map(String.init).joined(separator: "‑")
    }

    static func valveFingering(
        midi: Int, fundamental: Int, partials: [Int], valveCount: Int, compensating: Bool, thumb: Bool,
        advice: ([Int]) -> String?
    ) -> Fingering? {
        // Above the 2nd partial, long combinations are never the standard choice.
        guard let (partial, lowering) = choosePartial(
            midi: midi, fundamental: fundamental, partials: partials,
            maxLowering: { n in
                let longest = (0...11).last { !combinations(lowering: $0, valveCount: valveCount).isEmpty } ?? 0
                return n >= 3 ? min(6, longest) : longest
            })
        else { return nil }

        let combos = combinations(lowering: lowering, valveCount: valveCount)
        let primary = combos[0]
        let harmonic = partialDeviation(partial)
        let valveSharp = combinationSharpness(primary, lowering: lowering, compensating: compensating)
        let tendency = harmonic + valveSharp
        // Well past half a semitone the fingering isn't a real option (e.g. non-compensating
        // low register) — the note has to be faked or lipped far down.
        guard abs(tendency) <= 60 else { return nil }

        var reasons: [String] = []
        if abs(harmonic) >= 5 {
            reasons.append("\(ordinal(partial)) partial runs \(abs(Int(harmonic.rounded())))¢ \(harmonic < 0 ? "flat" : "sharp")")
        }
        if valveSharp >= 5 {
            var text = "\(valveLabel(primary)) runs ~\(Int(valveSharp.rounded()))¢ sharp"
            // Only advise lowering when the note is actually sharp overall (a flat partial can cancel it).
            if tendency > 5, let tip = advice(primary) { text += " — \(tip)" }
            reasons.append(text)
        }

        // Horn players write the B♭ side as "T" (thumb) plus any valves: T, T 1‑2…
        func name(_ v: [Int]) -> String {
            guard thumb else { return valveLabel(v) }
            return v.isEmpty ? "T" : "T " + valveLabel(v)
        }
        return Fingering(
            kind: .valves(primary, thumb: thumb),
            label: name(primary),
            alternate: combos.count > 1 ? name(combos[1]) : nil,
            partial: partial,
            tendencyCents: tendency,
            tendencyNote: reasons.isEmpty ? nil : reasons.joined(separator: " · "))
    }

    // MARK: Trombone

    static let trombonePartials = [1, 2, 3, 4, 5, 6, 8, 9, 10, 12]

    /// Approximate B♭-side slide location of trigger positions T1…T5 (F-side positions sit further out).
    static let triggerSlideLocation: [Double] = [1, 2.5, 4, 5, 6.3]

    static func triggerLabel(_ t: Int) -> String {
        switch t {
        case 1: "T1"
        case 2: "T2 (slide between 2nd and 3rd)"
        case 3: "T3 (slide ≈ 4th)"
        case 4: "T4 (slide ≈ 5th)"
        default: "T5 (slide just past 6th)"
        }
    }

    static func slidePosition(midi: Int, fAttachment: Bool) -> Fingering? {
        // B♭ side: positions 1–7 lower 0–6 semitones. The 9th partial is only used in 1st (C5).
        let straight = choosePartial(midi: midi, fundamental: 34, partials: trombonePartials,
                                     maxLowering: { n in n == 9 ? 0 : 6 })
        // F side (trigger): T1–T5. Low C (T6) is past the end of the slide on a standard
        // F attachment, like B1.
        let fSide = fAttachment
            ? choosePartial(midi: midi, fundamental: 29, partials: [2, 3, 4], maxLowering: { _ in 4 })
            : nil

        let chosen: (partial: Int, lowering: Int, trigger: Bool)
        var alternate: String?
        if let s = straight {
            chosen = (s.partial, s.lowering, false)
            if let f = fSide, s.lowering >= 5, f.lowering < s.lowering {
                alternate = triggerLabel(f.lowering + 1)  // C3: 6th or T1; B2: 7th or T2
            } else if midi == 66 || midi == 67 {
                // The 7th partial is flat, so its positions are played raised: F♯4 raised 3rd, G4 raised 2nd.
                alternate = midi == 66 ? "raised 3rd" : "raised 2nd"
            } else if let alt = choosePartial(
                midi: midi, fundamental: 34,
                partials: trombonePartials.filter { $0 > s.partial && $0 != 9 },
                maxLowering: { n in n >= 8 ? 3 : 6 }) {
                // Taught alternates only: e.g. D4 1st/4th, F3 1st/6th, B♭3 1st/5th, C5 1st/3rd.
                alternate = positionName(alt.lowering + 1)
            }
        } else if let f = fSide {
            chosen = (f.partial, f.lowering, true)
        } else {
            return nil
        }

        let position = chosen.lowering + 1
        let harmonic = partialDeviation(chosen.partial)
        var note: String?
        if abs(harmonic) >= 5 {
            let fix: String
            if harmonic < 0 {
                fix = position == 1 && !chosen.trigger ? "lip it up or use an alternate" : "bring the slide in a little"
            } else {
                fix = "push the slide out a little"
            }
            note = "\(ordinal(chosen.partial)) partial runs \(abs(Int(harmonic.rounded())))¢ \(harmonic < 0 ? "flat" : "sharp") — \(fix)"
        }
        return Fingering(
            kind: .slide(position: position, trigger: chosen.trigger),
            label: chosen.trigger ? triggerLabel(position) : "\(positionName(position)) position",
            alternate: alternate,
            partial: chosen.partial,
            tendencyCents: harmonic,
            tendencyNote: note)
    }

    static func positionName(_ p: Int) -> String { ordinal(p) }

    static func ordinal(_ n: Int) -> String {
        let suffix = switch n % 100 {
        case 11, 12, 13: "th"
        default: switch n % 10 { case 1: "st"; case 2: "nd"; case 3: "rd"; default: "th" }
        }
        return "\(n)\(suffix)"
    }
}
