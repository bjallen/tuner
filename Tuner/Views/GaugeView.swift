import SwiftUI
import TunerCore

/// The hero: a ±50¢ arc with a glowing marker, the note name in the middle.
struct GaugeView: View {
    var reading: TunerReading?
    var name: NoteName?
    var tolerance: Double

    private let sweep = 150.0 // degrees

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            // Leave room above the arc for the bead and its glow.
            let topPad = 36.0
            let radius = max(80, min(size.width / 2 - 48, (size.height - topPad) * 0.92))
            let center = CGPoint(x: size.width / 2, y: topPad + radius)
            let cents = reading.map { max(-50, min(50, $0.cents)) }
            let color = reading.map { Theme.color(cents: $0.cents, tolerance: tolerance) } ?? Theme.dim
            let inTune = reading.map { abs($0.cents) <= tolerance } ?? false

            ZStack {
                Canvas { ctx, _ in
                    drawScale(ctx, center: center, radius: radius)
                    if let cents { drawIndicator(ctx, center: center, radius: radius, cents: cents, color: color, inTune: inTune) }
                }

                noteLabel(color: color, inTune: inTune)
                    .position(x: center.x, y: center.y - radius * 0.44)
            }
        }
    }

    private func angle(_ cents: Double) -> Angle {
        .degrees(-90 + cents / 50 * sweep / 2)
    }

    private func point(_ center: CGPoint, _ r: Double, _ a: Angle) -> CGPoint {
        CGPoint(x: center.x + r * cos(a.radians), y: center.y + r * sin(a.radians))
    }

    private func arc(_ center: CGPoint, _ r: Double, from: Double, to: Double) -> Path {
        Path { p in p.addArc(center: center, radius: r, startAngle: angle(from), endAngle: angle(to), clockwise: false) }
    }

    private func drawScale(_ ctx: GraphicsContext, center: CGPoint, radius: Double) {
        // Track
        ctx.stroke(arc(center, radius, from: -50, to: 50), with: .color(.white.opacity(0.06)),
                   style: StrokeStyle(lineWidth: 26, lineCap: .round))
        // Flat / sharp tint
        ctx.stroke(arc(center, radius, from: -50, to: -tolerance),
                   with: .linearGradient(Gradient(colors: [Theme.flat.opacity(0.22), Theme.flat.opacity(0.04)]),
                                         startPoint: point(center, radius, angle(-50)), endPoint: point(center, radius, angle(0))),
                   style: StrokeStyle(lineWidth: 26))
        ctx.stroke(arc(center, radius, from: tolerance, to: 50),
                   with: .linearGradient(Gradient(colors: [Theme.sharp.opacity(0.04), Theme.sharp.opacity(0.22)]),
                                         startPoint: point(center, radius, angle(0)), endPoint: point(center, radius, angle(50))),
                   style: StrokeStyle(lineWidth: 26))
        // In-tune zone
        ctx.stroke(arc(center, radius, from: -tolerance, to: tolerance), with: .color(Theme.inTune.opacity(0.28)),
                   style: StrokeStyle(lineWidth: 26))

        // Ticks
        for c in stride(from: -50, through: 50, by: 5) {
            let major = c % 10 == 0
            let a = angle(Double(c))
            let inner = radius - 13 - (major ? 16 : 9)
            var p = Path()
            p.move(to: point(center, inner, a))
            p.addLine(to: point(center, radius - 17, a))
            ctx.stroke(p, with: .color(.white.opacity(c == 0 ? 0.9 : major ? 0.5 : 0.22)),
                       lineWidth: c == 0 ? 2.5 : major ? 1.5 : 1)
            if major, c != 0 {
                let label = Text("\(c > 0 ? "+" : "")\(c)")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.dim)
                ctx.draw(label, at: point(center, inner - 14, a))
            }
        }
        ctx.draw(Text("♭").font(.system(size: 22, weight: .light)).foregroundStyle(Theme.flat.opacity(0.8)),
                 at: point(center, radius + 30, angle(-50)))
        ctx.draw(Text("♯").font(.system(size: 22, weight: .light)).foregroundStyle(Theme.sharp.opacity(0.8)),
                 at: point(center, radius + 30, angle(50)))
    }

    private func drawIndicator(_ ctx: GraphicsContext, center: CGPoint, radius: Double, cents: Double, color: Color, inTune: Bool) {
        // Fill from centre to current deviation
        var glow = ctx
        glow.addFilter(.blur(radius: inTune ? 14 : 8))
        let fill = arc(center, radius, from: min(0, cents), to: max(0, cents))
        glow.stroke(fill, with: .color(color.opacity(0.7)), style: StrokeStyle(lineWidth: 26, lineCap: .butt))
        ctx.stroke(fill, with: .color(color.opacity(0.85)), style: StrokeStyle(lineWidth: 26, lineCap: .butt))

        if inTune {
            var halo = ctx
            halo.addFilter(.blur(radius: 22))
            halo.stroke(arc(center, radius, from: -tolerance, to: tolerance), with: .color(Theme.inTune.opacity(0.9)),
                        style: StrokeStyle(lineWidth: 34, lineCap: .round))
        }

        // Marker bead
        let p = point(center, radius, angle(cents))
        let bead = Path(ellipseIn: CGRect(x: p.x - 17, y: p.y - 17, width: 34, height: 34))
        var beadGlow = ctx
        beadGlow.addFilter(.blur(radius: 12))
        beadGlow.fill(bead, with: .color(color))
        ctx.fill(bead, with: .color(.white))
        ctx.stroke(bead, with: .color(color), lineWidth: 5)
    }

    @ViewBuilder
    private func noteLabel(color: Color, inTune: Bool) -> some View {
        VStack(spacing: 2) {
            if let name {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(name.letter)
                        .font(.system(size: 124, weight: .semibold, design: .rounded))
                    VStack(alignment: .leading, spacing: -6) {
                        Text(name.accidental.isEmpty ? " " : name.accidental)
                            .font(.system(size: 54, weight: .medium, design: .rounded))
                        Text("\(name.octave)")
                            .font(.system(size: 30, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.dim)
                    }
                }
                .foregroundStyle(inTune ? Theme.inTune : .white)
                .shadow(color: inTune ? Theme.inTune.opacity(0.6) : .clear, radius: 18)

                if let r = reading {
                    Text(formatCents(r.cents))
                        .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(color)
                        .contentTransition(.numericText())
                    Text(String(format: "%.1f Hz", r.frequency))
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.dim)
                }
            } else {
                Text("—")
                    .font(.system(size: 124, weight: .thin, design: .rounded))
                    .foregroundStyle(.white.opacity(0.25))
                Text("Play a note")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.dim)
            }
        }
        .animation(.easeOut(duration: 0.12), value: name)
    }
}
