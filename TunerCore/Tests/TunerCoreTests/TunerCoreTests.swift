import Foundation
import Testing
@testable import TunerCore

private func cents(_ a: Double, _ b: Double) -> Double { 1200 * log2(a / b) }

@Suite("PitchDetector")
struct PitchDetectorTests {
    let sr = 48_000.0

    func detect(_ f: Double, harmonics: [Double] = ToneSynth.brassHarmonics, noise: Double = 0, sampleRate: Double = 48_000) -> PitchEstimate? {
        let d = PitchDetector(sampleRate: sampleRate)
        var phase = 0.0
        let s = ToneSynth.render(frequency: f, sampleRate: sampleRate, count: d.bufferSize, harmonics: harmonics, phase: &phase, noise: noise)
        return d.analyze(s)
    }

    @Test("Brass tones across the full euphonium range are within 1¢",
          arguments: [41.2, 46.25, 58.27, 82.41, 116.54, 174.61, 233.08, 293.66, 349.23, 466.16, 587.33, 698.46, 932.33])
    func brassAccuracy(f: Double) throws {
        let e = try #require(detect(f))
        #expect(abs(cents(e.frequency, f)) < 1.0, "got \(e.frequency) for \(f)")
        #expect(e.clarity > 0.9)
    }

    @Test("Pure sines are within 1¢", arguments: [55.0, 110.0, 220.0, 440.0, 880.0, 1200.0])
    func sineAccuracy(f: Double) throws {
        let e = try #require(detect(f, harmonics: [1]))
        #expect(abs(cents(e.frequency, f)) < 1.0, "got \(e.frequency) for \(f)")
    }

    @Test("Pedal tone with a weak fundamental isn't read an octave high")
    func weakFundamental() throws {
        // Pedal B♭1: fundamental much quieter than upper harmonics.
        let e = try #require(detect(58.27, harmonics: [0.15, 1.0, 0.9, 0.6, 0.4, 0.25]))
        #expect(abs(cents(e.frequency, 58.27)) < 2)
    }

    @Test("Noisy signal (~20 dB SNR) tracks within 2¢ after the app's 5-frame median")
    func noisy() throws {
        let d = PitchDetector(sampleRate: sr)
        var phase = 0.0
        var freqs: [Double] = []
        for _ in 0..<5 {
            let s = ToneSynth.render(frequency: 233.08, sampleRate: sr, count: d.bufferSize, phase: &phase, noise: 0.1)
            freqs.append(try #require(d.analyze(s)).frequency)
        }
        let median = freqs.sorted()[2]
        #expect(abs(cents(median, 233.08)) < 2)
    }

    @Test("Works at 44.1 kHz too")
    func otherSampleRate() throws {
        let e = try #require(detect(116.54, sampleRate: 44_100))
        #expect(abs(cents(e.frequency, 116.54)) < 1)
    }

    @Test("Silence and white noise produce no pitch")
    func silenceAndNoise() {
        let d = PitchDetector(sampleRate: sr)
        #expect(d.analyze([Float](repeating: 0, count: d.bufferSize)) == nil)
        var g = SystemRandomNumberGenerator()
        let noise = (0..<d.bufferSize).map { _ in Float.random(in: -0.3...0.3, using: &g) }
        #expect(d.analyze(noise) == nil)
    }

    @Test("Short buffers are rejected")
    func shortBuffer() {
        let d = PitchDetector(sampleRate: sr)
        #expect(d.analyze([Float](repeating: 0.1, count: 100)) == nil)
    }
}

@Suite("Notes")
struct NoteTests {
    @Test func midiMath() {
        let m = PitchMath()
        #expect(abs(m.midi(forFrequency: 440) - 69) < 1e-9)
        #expect(abs(m.frequency(forMidi: 58) - 233.0819) < 1e-3) // B♭3
        let (n, c) = m.nearest(frequency: 440 * pow(2, 10.0 / 1200))
        #expect(n == 69)
        #expect(abs(c - 10) < 1e-6)
    }

    @Test func customReference() {
        let m = PitchMath(referenceA4: 442)
        let (n, c) = m.nearest(frequency: 442)
        #expect(n == 69 && abs(c) < 1e-9)
    }

    @Test func names() {
        #expect(NoteName(midi: 58).text == "B♭3")
        #expect(NoteName(midi: 34).text == "B♭1")
        #expect(NoteName(midi: 60).text == "C4")
        #expect(NoteName(midi: 66).text == "F♯4")
        #expect(NoteName(midi: 63).text == "E♭4")
    }

    @Test func transposingNotations() {
        // Concert B♭2 is written C4 in treble-clef B♭ (euphonium/trombone in brass band).
        #expect(NoteName(midi: 46 + Notation.trebleClefBb.semitones).text == "C4")
        #expect(NoteName(midi: 46 + Notation.concert.semitones).text == "B♭2")
        // Concert B♭3 is written C4 on trumpet/clarinet in B♭, and F4 on horn in F.
        #expect(NoteName(midi: 58 + Notation.bb.semitones).text == "C4")
        #expect(NoteName(midi: 58 + Notation.hornF.semitones).text == "F4")
        // Written parts spell G♯ (concert F♯ on trumpet), concert parts keep A♭.
        #expect(Notation.bb.name(concertMidi: 66).text == "G♯4")
        #expect(Notation.concert.name(concertMidi: 68).text == "A♭4")
    }
}

@Suite("Euphonium fingering")
struct EuphoniumFingeringTests {
    static let fourValveChart: [(Int, [Int])] = [
        (46, [Int]()), (45, [2]), (44, [1]), (43, [1, 2]), (42, [2, 3]), (41, [4]), (40, [2, 4]),
        (39, [1, 4]), (38, [1, 2, 4]), (36, [1, 3, 4]), (35, [1, 2, 3, 4]), (34, []),
        (53, []), (52, [2]), (48, [4]), (47, [2, 4]), (58, []), (57, [2]),
        (60, [1]), (59, [1, 2]), (62, []), (65, []), (64, [2]), (63, [1]),
        (66, [2, 3]), (67, [1, 2]), (68, [1]), (69, [2]), (70, []),
        (71, [1, 2]), (72, [1]), (73, [2]), (74, []), (75, [1]), (76, [2]), (77, []),
    ]

    func f(_ midi: Int, _ s: InstrumentSetup = .fourValveCompensating) -> Fingering? {
        Instrument.euphonium.fingering(forConcertMidi: midi, setup: s)
    }

    @Test("Standard 4-valve fingerings", arguments: Self.fourValveChart)
    func fourValve(midi: Int, valves: [Int]) throws {
        let fg = try #require(f(midi))
        #expect(fg.valves == valves, "\(NoteName(midi: midi).text): got \(fg.valves)")
    }

    @Test func threeValveSubstitutes() throws {
        #expect(try #require(f(48, .threeValve)).valves == [1, 3])     // C3
        #expect(try #require(f(40, .threeValve)).valves == [1, 2, 3])  // E2
        #expect(f(36, .threeValve) == nil)                              // low C2 not available on 3 valves
    }

    @Test func fifthPartialIsFlat() throws {
        let d4 = try #require(f(62))
        #expect(d4.partial == 5)
        #expect(d4.tendencyCents < -13 && d4.tendencyCents > -15)
        #expect(d4.tendencyNote?.contains("flat") == true)
    }

    @Test func combinationsRunSharpUnlessCompensated() throws {
        let nonComp = try #require(f(42, .fourValve)) // F♯2 = 2-3
        #expect(nonComp.tendencyCents > 10)
        let lowEb = try #require(f(39, .fourValve)) // 1-4: +48¢
        let lowEbComp = try #require(f(39, .fourValveCompensating))
        #expect(lowEb.tendencyCents > 40)
        #expect(abs(lowEbComp.tendencyCents) < 5)
        #expect(f(36, .fourValve) == nil) // low C on 1-3-4 non-comp is ~+137¢: not a real fingering
        #expect(f(36, .fourValveCompensating) != nil)
    }

    @Test func outsideRange() {
        #expect(f(20) == nil)
    }
}

@Suite("Trumpet fingering")
struct TrumpetFingeringTests {
    static let trumpetChart: [(Int, [Int])] = [
        (54, [1, 2, 3]), (55, [1, 3]), (56, [2, 3]), (57, [1, 2]), (58, [1]), (59, [2]),
        (60, []), (61, [1, 2, 3]), (62, [1, 3]), (63, [2, 3]), (64, [1, 2]), (65, [1]), (66, [2]),
        (67, []), (68, [2, 3]), (69, [1, 2]), (70, [1]), (71, [2]), (72, []),
        (73, [1, 2]), (74, [1]), (75, [2]), (76, []), (77, [1]), (78, [2]), (79, []),
        (80, [2, 3]), (81, [1, 2]), (82, [1]), (83, [2]), (84, []),
    ]

    /// (written MIDI, valves) — the standard B♭ trumpet chart, written F♯3 to C6.
    @Test("Standard chart", arguments: Self.trumpetChart)
    func chart(written: Int, valves: [Int]) throws {
        let fg = try #require(Instrument.trumpet.fingering(forConcertMidi: written - 2, setup: .standard))
        #expect(fg.valves == valves, "written \(NoteName(midi: written).text): got \(fg.valves)")
    }

    @Test func noLoweringAdviceWhenNetTendencyIsFlat() throws {
        // Written C♯5: 1‑2 on the flat 5th partial nets about −3¢ — don't tell them to lower it.
        let cs5 = try #require(Instrument.trumpet.fingering(forConcertMidi: 71, setup: .standard))
        #expect(cs5.valves == [1, 2])
        #expect(cs5.tendencyNote?.contains("slide") != true)
    }

    @Test func lowDNeedsThirdSlide() throws {
        let d4 = try #require(Instrument.trumpet.fingering(forConcertMidi: 60, setup: .standard)) // written D4 = 1-3
        #expect(d4.tendencyCents > 20)
        #expect(d4.tendencyNote?.contains("3rd-valve slide") == true)
    }
}

@Suite("French horn fingering")
struct HornFingeringTests {
    static let hornChart: [(Int, [Int], Bool)] = [
        (48, [Int](), false), (50, [1, 3], false), (52, [1, 2], false), (55, [], false),
        (60, [], false), (62, [1], false), (64, [], false), (65, [1], false), (66, [2], false), (67, [], false),
        (70, [1], true), (71, [2], true), (72, [], true),
        (73, [2, 3], true), (74, [1, 2], true), (75, [1], true), (76, [2], true), (77, [], true),
        (68, [2, 3], true), (69, [1, 2], true),
    ]

    func f(_ written: Int, _ s: InstrumentSetup = .doubleHorn) -> Fingering? {
        Instrument.frenchHorn.fingering(forConcertMidi: written - 7, setup: s)
    }

    /// (written MIDI, valves, thumb) — double horn: F side to written G4, B♭ side above.
    @Test("Double horn chart", arguments: Self.hornChart)
    func doubleChart(written: Int, valves: [Int], thumb: Bool) throws {
        let fg = try #require(f(written))
        #expect(fg.kind == .valves(valves, thumb: thumb), "written \(NoteName(midi: written).text): got \(fg.kind)")
    }

    @Test func singleHornNeverUsesThumb() throws {
        for w in 48...84 {
            if let fg = f(w, .singleFHorn), case .valves(_, let thumb) = fg.kind { #expect(!thumb) }
        }
        #expect(try #require(f(72, .singleFHorn)).valves == []) // written C5 open on F
        #expect(try #require(f(69, .singleFHorn)).valves == [1, 2]) // written A4 = 1-2 on F
    }

    @Test func doubleHornA4OffersOpenThumbAsAlternate() throws {
        let a4 = try #require(f(69))
        #expect(a4.label == "T 1‑2")
        #expect(a4.alternate == "T")
    }
}

@Suite("Trombone positions")
struct TrombonePositionTests {
    static let tromboneChart: [(Int, Int)] = [
        (46, 1), (45, 2), (44, 3), (43, 4), (42, 5), (41, 6), (40, 7),
        (53, 1), (52, 2), (51, 3), (50, 4), (49, 5), (48, 6), (47, 7),
        (58, 1), (57, 2), (56, 3), (55, 4), (54, 5),
        (62, 1), (61, 2), (60, 3), (65, 1), (64, 2), (63, 3),
        (66, 5), (67, 4), (68, 3), (69, 2), (70, 1),
    ]

    func f(_ midi: Int, _ s: InstrumentSetup = .straightTrombone) -> Fingering? {
        Instrument.trombone.fingering(forConcertMidi: midi, setup: s)
    }

    /// (concert MIDI, position) — standard tenor trombone positions.
    @Test("Standard positions", arguments: Self.tromboneChart)
    func positions(midi: Int, position: Int) throws {
        let fg = try #require(f(midi))
        #expect(fg.kind == .slide(position: position, trigger: false), "\(NoteName(midi: midi).text): got \(fg.kind)")
    }

    @Test func missingLowNotesNeedTheTrigger() throws {
        #expect(f(38) == nil) // D2: no straight position
        let d2 = try #require(f(38, .fAttachment))
        #expect(d2.kind == .slide(position: 4, trigger: true))
        let c3 = try #require(f(48, .fAttachment))
        #expect(c3.kind == .slide(position: 6, trigger: false))
        #expect(c3.alternate == "T1")
        #expect(f(35, .fAttachment) == nil) // B1: the famous missing note
        #expect(f(36, .fAttachment) == nil) // C2 would be T6: past the end of the slide
        #expect(d2.label.contains("≈ 5th"))  // T4 sits near 5th, not 4th
        #expect(d2.slideLocation == 5)
    }

    @Test func upperRegisterAlternatesAreTheTaughtOnes() throws {
        #expect(try #require(f(66)).alternate == "raised 3rd")  // F♯4
        #expect(try #require(f(67)).alternate == "raised 2nd")  // G4
        #expect(try #require(f(68)).alternate == nil)           // A♭4
        #expect(try #require(f(70)).alternate == nil)           // B♭4
        #expect(try #require(f(71)).kind == .slide(position: 4, trigger: false)) // B4 in 4th
        let c5 = try #require(f(72))
        #expect(c5.kind == .slide(position: 1, trigger: false))
        #expect(c5.alternate == "3rd")
        #expect(try #require(f(53)).alternate == "6th") // F3
    }

    @Test func d4AlternateIsFourth() throws {
        let d4 = try #require(f(62))
        #expect(d4.alternate == "4th")
        #expect(d4.tendencyCents < -13)
    }
}

@Suite("Clarinet")
struct ClarinetTests {
    @Test func registers() throws {
        func label(_ written: Int) -> String? {
            Instrument.clarinet.fingering(forConcertMidi: written - 2, setup: .standard)?.label
        }
        #expect(label(55) == "Chalumeau register")   // written G3
        #expect(label(69) == "Throat tones")         // written A4
        #expect(label(72) == "Clarion register")     // written C5
        #expect(label(88) == "Altissimo register")   // written E6
    }
}

@Suite("Instrument profiles")
struct InstrumentProfileTests {
    @Test("Detector range covers each instrument's map range", arguments: Instrument.allCases)
    func detectorCoversRange(_ i: Instrument) {
        let m = PitchMath()
        #expect(m.frequency(forMidi: Double(i.concertRange.lowerBound)) >= i.frequencyRange.lowerBound)
        #expect(m.frequency(forMidi: Double(i.concertRange.upperBound)) <= i.frequencyRange.upperBound)
    }

    @Test("Every note in range has a hint, except known gaps", arguments: [Instrument.trumpet, .clarinet])
    func coverage(_ i: Instrument) {
        for midi in i.concertRange {
            #expect(i.fingering(forConcertMidi: midi, setup: i.setups[0]) != nil, "\(i.name) \(NoteName(midi: midi).text)")
        }
    }
}

@Suite("PitchStabilizer")
struct StabilizerTests {
    func est(_ f: Double, clarity: Double = 0.95) -> PitchEstimate {
        PitchEstimate(frequency: f, clarity: clarity, levelDB: -20)
    }

    @Test func settlesOnNoteAndCents() throws {
        var s = PitchStabilizer()
        let f = 233.08 * pow(2, 8.0 / 1200) // B♭3 +8¢
        var r: TunerReading?
        for i in 0..<40 { r = s.ingest(est(f), at: Double(i) * 0.02) }
        let reading = try #require(r)
        #expect(reading.midi == 58)
        #expect(abs(reading.cents - 8) < 0.5)
        #expect(reading.heldFor > 0.5)
        #expect(try #require(reading.steadiness) < 0.5)
    }

    @Test func hysteresisPreventsFlicker() throws {
        var s = PitchStabilizer()
        let base = 233.08
        for i in 0..<10 { s.ingest(est(base * pow(2, 45.0 / 1200)), at: Double(i) * 0.02) }
        // Wobble across the 50¢ boundary — should stay on B♭.
        var r: TunerReading?
        for i in 10..<20 { r = s.ingest(est(base * pow(2, (i.isMultiple(of: 2) ? 55.0 : 48.0) / 1200)), at: Double(i) * 0.02) }
        #expect(try #require(r).midi == 58)
    }

    @Test func switchesOnRealNoteChange() throws {
        var s = PitchStabilizer()
        for i in 0..<10 { s.ingest(est(233.08), at: Double(i) * 0.02) }
        var r: TunerReading?
        for i in 10..<20 { r = s.ingest(est(261.63), at: Double(i) * 0.02) }
        let reading = try #require(r)
        #expect(reading.midi == 60)
        #expect(abs(reading.cents) < 1)
    }

    @Test func singleGlitchFrameDoesNotSwitchOrResetHold() throws {
        var s = PitchStabilizer()
        for i in 0..<20 { s.ingest(est(233.08), at: Double(i) * 0.02) }
        let glitchReading = s.ingest(est(466.16), at: 0.40) // one octave-error frame
        let glitch = try #require(glitchReading)
        #expect(glitch.midi == 58)
        let afterReading = s.ingest(est(233.08), at: 0.42)
        let after = try #require(afterReading)
        #expect(after.midi == 58)
        #expect(after.heldFor > 0.4)
    }

    @Test func silenceWithoutFramesEndsTheNote() throws {
        var s = PitchStabilizer()
        for i in 0..<10 { s.ingest(est(233.08), at: Double(i) * 0.02) }
        let late = s.ingest(est(233.08), at: 5.0)
        let r = try #require(late)
        #expect(r.heldFor == 0)
    }

    @Test func rejectsLowClarityAndClearsAfterDropout() {
        var s = PitchStabilizer()
        #expect(s.ingest(est(233.08, clarity: 0.3), at: 0) == nil)
        s.ingest(est(233.08), at: 0.1)
        #expect(s.ingest(nil, at: 0.15) != nil)  // brief gap tolerated
        #expect(s.ingest(nil, at: 0.6) == nil)   // long gap clears
    }
}

@Suite("TendencyTracker")
struct TendencyTests {
    @Test func meansAndWorstNotes() throws {
        var t = TendencyTracker()
        for _ in 0..<20 { t.record(midi: 62, cents: -15) }
        for _ in 0..<20 { t.record(midi: 58, cents: 2) }
        for _ in 0..<3 { t.record(midi: 60, cents: 40) } // too few samples
        t.record(midi: 58, cents: 300) // ignored outlier
        #expect(abs(try #require(t.stat(for: 62)).mean + 15) < 1e-9)
        #expect(t.stat(for: 60) == nil)
        #expect(t.worstNotes().first?.midi == 62)
        #expect(t.stats[58]?.count == 20)
    }
}
