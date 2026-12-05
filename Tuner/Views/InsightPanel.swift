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

    private var cardTitle: String {
        switch model.instrument {
        case .trombone: "Slide position"
        case .clarinet: "Register"
        default: "Fingering"
        }
    }

    private var fingeringCard: some View {
        Card(title: cardTitle) {
            let fingering = model.fingering
            switch model.instrument {
            case .trombone:
                SlideView(fingering: fingering, hasTrigger: model.setup == .fAttachment)
                    .frame(height: 44)
            case .clarinet:
                EmptyView()
            default:
                valveButtons(fingering)
            }

            if let f = fingering {
                HStack(spacing: 6) {
                    Text(f.label).font(.system(size: 15, weight: .semibold))
                    if let alt = f.alternate {
                        Text("or \(alt)").font(.system(size: 13)).foregroundStyle(Theme.dim)
                    }
                    Spacer()
                    if let p = f.partial {
                        Text(p == 1 ? "pedal" : "\(ordinal(p)) partial")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.dim)
                    }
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
                } else if f.partial != nil {
                    Label("Sits well on most instruments", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                        .symbolRenderingMode(.multicolor)
                }
            } else {
                Text(model.reading == nil ? "Play a note to see \(model.instrument == .clarinet ? "its register" : "how to play it")"
                                          : "Outside the usual range")
                    .font(.system(size: 13)).foregroundStyle(Theme.dim)
            }
        }
    }

    private var valveCount: Int {
        model.instrument == .euphonium && model.setup != .threeValve ? 4 : 3
    }

    @ViewBuilder
    private func valveButtons(_ fingering: Fingering?) -> some View {
        let (pressed, thumb): ([Int], Bool) = {
            if case .valves(let v, let t)? = fingering?.kind { return (v, t) }
            return ([], false)
        }()
        HStack(spacing: 10) {
            if model.instrument == .frenchHorn, model.setup == .doubleHorn {
                ValveButton(label: "T", pressed: thumb)
                    .help("Thumb valve (B♭ side)")
            }
            ForEach(1...valveCount, id: \.self) { v in
                ValveButton(label: "\(v)", pressed: pressed.contains(v))
            }
        }
        .animation(.easeOut(duration: 0.15), value: pressed)
        .animation(.easeOut(duration: 0.15), value: thumb)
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
        switch n { case 1: "1st"; case 2: "2nd"; case 3: "3rd"; default: "\(n)th" }
    }
}

struct ValveButton: View {
    var label: String
    var pressed: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(pressed ? AnyShapeStyle(LinearGradient(colors: [Theme.brassLight, Theme.brass], startPoint: .top, endPoint: .bottom))
                              : AnyShapeStyle(Color.white.opacity(0.05)))
            Circle().strokeBorder(pressed ? Theme.brassLight : Color.white.opacity(0.18), lineWidth: 1.5)
            Text(label)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(pressed ? Theme.ink : Theme.dim)
        }
        .frame(width: 40, height: 40)
        .shadow(color: pressed ? Theme.brass.opacity(0.6) : .clear, radius: 8)
    }
}

/// Trombone slide: seven positions along a track, the current one lit; trigger badge for F side.
struct SlideView: View {
    var fingering: Fingering?
    /// Reserve room for the trigger badge whenever the instrument has one, so positions don't shift.
    var hasTrigger: Bool

    var body: some View {
        let trigger: Bool = {
            if case .slide(_, let t)? = fingering?.kind { return t }
            return false
        }()
        // Where the slide physically goes (trigger positions sit further out than their numbers).
        let location = fingering?.slideLocation
        GeometryReader { geo in
            let inset = 14.0
            let track = max(0, geo.size.width - 2 * inset - (hasTrigger ? 34 : 0))
            let step = track / 6
            let x = { (p: Double) in inset + (p - 1) * step }
            ZStack(alignment: .topLeading) {
                Capsule().fill(Color.white.opacity(0.08))
                    .frame(width: track + 8, height: 6)
                    .offset(x: inset - 4, y: 10)
                if let location {
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.brass, Theme.brassLight], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(0, x(location) - inset + 8), height: 6)
                        .offset(x: inset - 4, y: 10)
                }
                ForEach(1...7, id: \.self) { p in
                    let lit = !trigger && Double(p) == location
                    VStack(spacing: 4) {
                        Circle()
                            .fill(lit ? Theme.brassLight : Color.white.opacity(0.25))
                            .frame(width: lit ? 18 : 8, height: lit ? 18 : 8)
                            .shadow(color: lit ? Theme.brass : .clear, radius: 6)
                            .frame(height: 26)
                        Text("\(p)")
                            .font(.system(size: 11, weight: lit ? .bold : .medium, design: .rounded))
                            .foregroundStyle(lit ? Theme.brassLight : Theme.dim)
                    }
                    .frame(width: 24)
                    .offset(x: x(Double(p)) - 12)
                }
                if trigger, let location {
                    // Trigger positions fall between the B♭-side markings.
                    Circle()
                        .fill(Theme.brassLight)
                        .frame(width: 18, height: 18)
                        .shadow(color: Theme.brass, radius: 6)
                        .offset(x: x(location) - 9, y: 4)
                }
                if trigger {
                    Text("T")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 26, height: 26)
                        .background(Theme.brassLight, in: Circle())
                        .offset(x: geo.size.width - 28)
                        .help("F-attachment trigger")
                }
            }
            .animation(.easeOut(duration: 0.15), value: location)
        }
    }
}
