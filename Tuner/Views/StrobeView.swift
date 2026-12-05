import SwiftUI

/// Classic strobe-tuner band: the pattern drifts left when flat, right when sharp,
/// and stands still when you're dead on. Speed is proportional to the deviation,
/// so it reveals tiny errors the needle can't.
struct StrobeView: View {
    var cents: Double?
    var tolerance: Double

    @State private var motion = StrobeMotion()

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: cents == nil)) { timeline in
            Canvas { ctx, size in
                let now = timeline.date.timeIntervalSinceReferenceDate
                let offset = motion.advance(now: now, cents: cents)
                let color = cents.map { Theme.color(cents: $0, tolerance: tolerance) } ?? Theme.dim
                let active = cents != nil

                let rows = 3
                let rowHeight = size.height / Double(rows)
                for row in 0..<rows {
                    // Each row is a harmonic: double the frequency, double the speed.
                    let period = 56.0 / Double(1 << row)
                    let shift = (offset * Double(1 << row)).truncatingRemainder(dividingBy: period)
                    var x = -period + (shift < 0 ? shift + period : shift)
                    let y = Double(row) * rowHeight
                    while x < size.width {
                        let r = CGRect(x: x, y: y + 2, width: period / 2, height: rowHeight - 4)
                        ctx.fill(Path(roundedRect: r, cornerRadius: 2),
                                 with: .color(color.opacity(active ? 0.75 - Double(row) * 0.18 : 0.12)))
                        x += period
                    }
                }
                // Edge fades
                let fade = Gradient(colors: [Theme.ink, Theme.ink.opacity(0)])
                ctx.fill(Path(CGRect(x: 0, y: 0, width: 60, height: size.height)),
                         with: .linearGradient(fade, startPoint: .zero, endPoint: CGPoint(x: 60, y: 0)))
                ctx.fill(Path(CGRect(x: size.width - 60, y: 0, width: 60, height: size.height)),
                         with: .linearGradient(fade, startPoint: CGPoint(x: size.width, y: 0), endPoint: CGPoint(x: size.width - 60, y: 0)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))
        .accessibilityHidden(true)
    }
}

/// Integrates strobe position over time. A reference type so drawing can advance it
/// without triggering view updates.
final class StrobeMotion {
    private var last: Double?
    private var offset = 0.0

    /// Points per second per cent of deviation.
    private let speed = 9.0

    func advance(now: Double, cents: Double?) -> Double {
        defer { last = now }
        guard let last, let cents else { return offset }
        let dt = min(0.1, now - last)
        offset += cents * speed * dt
        if abs(offset) > 1e6 { offset = 0 }
        return offset
    }
}
