import SwiftUI
import TunerCore

/// Right-hand column: fingering, tendency explanation, steadiness, session worst notes.
struct InsightPanel: View {
    @Bindable var model: TunerModel

    var body: some View {
        VStack(spacing: 12) {
            fingeringCard
            steadinessCard
            sessionCard
            Spacer(minLength: 0)
        }
    }

    private var fingeringCard: some View {
        Card(title: "Fingering") {
            let fingering = model.fingering
            HStack(spacing: 10) {
                ForEach(1...model.valveSystem.valveCount, id: \.self) { v in
                    let pressed = fingering?.valves.contains(v) == true
                    ZStack {
                        Circle()
                            .fill(pressed ? AnyShapeStyle(LinearGradient(colors: [Theme.brassLight, Theme.brass], startPoint: .top, endPoint: .bottom))
                                          : AnyShapeStyle(Color.white.opacity(0.05)))
                        Circle().strokeBorder(pressed ? Theme.brassLight : Color.white.opacity(0.18), lineWidth: 1.5)
                        Text("\(v)")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(pressed ? Theme.ink : Theme.dim)
                    }
                    .frame(width: 40, height: 40)
                    .shadow(color: pressed ? Theme.brass.opacity(0.6) : .clear, radius: 8)
                }
            }
            .animation(.easeOut(duration: 0.15), value: fingering?.valves)

            if let f = fingering {
                HStack(spacing: 6) {
                    Text(f.label).font(.system(size: 15, weight: .semibold))
                    if let alt = f.alternate {
                        Text("or \(alt.map(String.init).joined(separator: "‑"))")
                            .font(.system(size: 13)).foregroundStyle(Theme.dim)
                    }
                    Spacer()
                    Text(f.partial == 1 ? "pedal" : "\(ordinal(f.partial)) partial")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.dim)
                }
                if let note = f.tendencyNote {
                    Label {
                        Text("Tends \(formatCents(f.tendencyCents)) — \(note)")
                    } icon: {
                        Image(systemName: f.tendencyCents < 0 ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                            .foregroundStyle(f.tendencyCents < 0 ? Theme.flat : Theme.sharp)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    Label("Sits well on most horns", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                        .symbolRenderingMode(.multicolor)
                }
            } else {
                Text(model.reading == nil ? "Play a note to see its fingering" : "Outside the usual range")
                    .font(.system(size: 13)).foregroundStyle(Theme.dim)
            }
        }
    }

    private var steadinessCard: some View {
        Card(title: "Long tone") {
            HStack(alignment: .firstTextBaseline) {
                if let s = model.reading?.steadiness {
                    Text(String(format: "±%.1f¢", s))
                        .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(steadinessColor(s))
                    Text(steadinessLabel(s))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.dim)
                } else {
                    Text("—").font(.system(size: 26, weight: .semibold, design: .rounded)).foregroundStyle(Theme.dim)
                    Text("hold a note").font(.system(size: 13)).foregroundStyle(Theme.dim)
                }
                Spacer()
                if let held = model.reading?.heldFor, held > 0.3 {
                    Text(String(format: "%.1fs", held))
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.dim)
                }
            }
        }
    }

    private var sessionCard: some View {
        Card(title: "This session") {
            let worst = model.tendencies.worstNotes(limit: 4).filter { abs($0.stat.mean) > model.tolerance }
            if worst.isEmpty {
                Text(model.tendencies.stats.isEmpty ? "Your note-by-note tendencies will collect here as you play."
                                                     : "Everything you've held is within ±\(Int(model.tolerance))¢. Nice.")
                    .font(.system(size: 12)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(worst, id: \.midi) { item in
                    HStack {
                        Text(model.writtenName(concertMidi: item.midi).text)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .frame(width: 44, alignment: .leading)
                        Text(item.stat.mean < 0 ? "flat" : "sharp")
                            .font(.system(size: 12)).foregroundStyle(Theme.dim)
                        Spacer()
                        Text(formatCents(item.stat.mean))
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.color(cents: item.stat.mean, tolerance: model.tolerance))
                    }
                }
            }
        }
    }

    private func steadinessColor(_ s: Double) -> Color {
        s < 2 ? Theme.inTune : s < 4 ? Theme.brassLight : Theme.sharp
    }

    private func steadinessLabel(_ s: Double) -> String {
        s < 1.5 ? "rock solid" : s < 3 ? "steady" : s < 5 ? "a little wobbly" : "unsettled"
    }

    private func ordinal(_ n: Int) -> String {
        switch n { case 2: "2nd"; case 3: "3rd"; default: "\(n)th" }
    }
}
