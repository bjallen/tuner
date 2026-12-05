import SwiftUI
import TunerCore

/// Your session's tuning fingerprint across the whole range: one column per note,
/// bar = your average deviation, gold tick = the textbook tendency for that fingering.
struct TendencyMapView: View {
    var tracker: TendencyTracker
    var currentMidi: Int?
    var valveSystem: ValveSystem
    var tolerance: Double
    var transposition: Transposition

    private let scale = 30.0 // cents at full bar height

    var body: some View {
        GeometryReader { geo in
            let notes = Array(EuphoniumFingering.rangeMidi)
            let w = geo.size.width / Double(notes.count)
            HStack(spacing: 0) {
                ForEach(notes, id: \.self) { midi in
                    column(midi: midi, height: geo.size.height)
                        .frame(width: w)
                }
            }
        }
    }

    @ViewBuilder
    private func column(midi: Int, height: Double) -> some View {
        let stat = tracker.stat(for: midi)
        let fingering = EuphoniumFingering.fingering(forConcertMidi: midi, system: valveSystem)
        let n = NoteName(midi: midi + transposition.semitones)
        let barArea = height - 22
        let half = barArea / 2
        let isCurrent = midi == currentMidi

        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 3)
                    .fill(isCurrent ? Theme.brass.opacity(0.22) : (n.isNatural ? Color.white.opacity(0.035) : Color.black.opacity(0.18)))
                    .padding(.horizontal, 1)
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)

                if let stat {
                    let h = min(1, abs(stat.mean) / scale) * half
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Theme.color(cents: stat.mean, tolerance: tolerance))
                        .frame(height: max(2, h))
                        .padding(.horizontal, 2.5)
                        .offset(y: stat.mean > 0 ? -h / 2 : h / 2)
                        .shadow(color: Theme.color(cents: stat.mean, tolerance: tolerance).opacity(0.5), radius: 4)
                }
                if let fingering, abs(fingering.tendencyCents) >= 3 {
                    let ty = -max(-1, min(1, fingering.tendencyCents / scale)) * half
                    Capsule()
                        .fill(Theme.brassLight.opacity(0.85))
                        .frame(height: 2)
                        .padding(.horizontal, 1)
                        .offset(y: ty)
                }
            }
            .frame(height: barArea)

            Text(label(n))
                .font(.system(size: 9, weight: isCurrent ? .bold : .medium, design: .rounded))
                .foregroundStyle(isCurrent ? Theme.brassLight : Theme.dim)
                .lineLimit(1)
                .fixedSize()
                .frame(height: 14)
        }
        .help(helpText(n, stat: stat, fingering: fingering))
    }

    /// Label C's (with octave), B♭'s and F's — enough landmarks without clutter.
    private func label(_ n: NoteName) -> String {
        switch n.pitchClass {
        case "C", "B♭", "F": n.pitchClass == "C" ? n.text : n.pitchClass
        default: ""
        }
    }

    private func helpText(_ n: NoteName, stat: TendencyTracker.Stat?, fingering: Fingering?) -> String {
        var lines = [n.text]
        if let fingering { lines.append("Fingering: \(fingering.label)") }
        if let stat {
            lines.append(String(format: "You: %+.1f¢ avg (±%.1f, %d samples)", stat.mean, stat.stddev, stat.count))
        } else {
            lines.append("No data yet")
        }
        if let note = fingering?.tendencyNote { lines.append("Typical: \(note)") }
        return lines.joined(separator: "\n")
    }
}
