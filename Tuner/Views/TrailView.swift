import SwiftUI
import TunerCore

/// Scrolling pitch history: cents vs time, note names marked where notes change.
/// Ideal for long tones — you can see drift, wobble and how fast you settle.
struct TrailView: View {
    var trail: [TrailPoint]
    var span: Double
    var tolerance: Double
    var transposition: Transposition

    private let range = 50.0

    var body: some View {
        // Scroll only while there's something recent to show.
        let idle = (trail.last.map { ProcessInfo.processInfo.systemUptime - $0.time > span + 0.5 }) ?? true
        TimelineView(.animation(minimumInterval: nil, paused: idle)) { _ in
            Canvas { ctx, size in
                let now = ProcessInfo.processInfo.systemUptime
                let left = 34.0
                let plotWidth = size.width - left
                func x(_ t: Double) -> Double { left + plotWidth * (1 - (now - t) / span) }
                func y(_ c: Double) -> Double { size.height / 2 - max(-range, min(range, c)) / range * (size.height / 2 - 6) }

                // Tolerance band and grid
                let band = CGRect(x: left, y: y(tolerance), width: plotWidth, height: y(-tolerance) - y(tolerance))
                ctx.fill(Path(band), with: .color(Theme.inTune.opacity(0.08)))
                for c in [-40.0, -20, 0, 20, 40] {
                    var p = Path()
                    p.move(to: CGPoint(x: left, y: y(c)))
                    p.addLine(to: CGPoint(x: size.width, y: y(c)))
                    ctx.stroke(p, with: .color(.white.opacity(c == 0 ? 0.25 : 0.06)),
                               style: StrokeStyle(lineWidth: 1, dash: c == 0 ? [] : [3, 4]))
                    ctx.draw(Text(c == 0 ? "0" : String(format: "%+.0f", c))
                                .font(.system(size: 9).monospacedDigit()).foregroundStyle(Theme.dim),
                             at: CGPoint(x: left - 6, y: y(c)), anchor: .trailing)
                }

                // Segments: break on note change or gaps.
                var segment: [TrailPoint] = []
                func flush() {
                    guard let first = segment.first else { return }
                    if segment.count > 1 {
                        var path = Path()
                        path.move(to: CGPoint(x: x(first.time), y: y(first.cents)))
                        for pt in segment.dropFirst() { path.addLine(to: CGPoint(x: x(pt.time), y: y(pt.cents))) }
                        let mean = segment.suffix(30).map(\.cents).reduce(0, +) / Double(min(30, segment.count))
                        let color = Theme.color(cents: mean, tolerance: tolerance)
                        var glow = ctx
                        glow.addFilter(.blur(radius: 5))
                        glow.stroke(path, with: .color(color.opacity(0.6)), lineWidth: 4)
                        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    }
                    let lx = x(first.time)
                    if lx > left - 10 {
                        ctx.draw(Text(NoteName(midi: first.midi + transposition.semitones).text)
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Theme.brassLight),
                                 at: CGPoint(x: max(left + 2, lx), y: 4), anchor: .topLeading)
                    }
                    segment.removeAll(keepingCapacity: true)
                }
                for pt in trail where now - pt.time <= span + 0.2 {
                    if let last = segment.last, last.midi != pt.midi || pt.time - last.time > 0.15 { flush() }
                    segment.append(pt)
                }
                flush()
            }
        }
    }
}
