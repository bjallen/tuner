import SwiftUI

enum Theme {
    static let brass = Color(.displayP3, red: 0.83, green: 0.62, blue: 0.22)
    static let brassLight = Color(.displayP3, red: 0.98, green: 0.84, blue: 0.52)
    static let inTune = Color(.displayP3, red: 0.36, green: 0.92, blue: 0.58)
    static let flat = Color(.displayP3, red: 0.36, green: 0.62, blue: 1.0)
    static let sharp = Color(.displayP3, red: 1.0, green: 0.42, blue: 0.36)
    static let ink = Color(.displayP3, red: 0.055, green: 0.05, blue: 0.045)
    static let panel = Color.white.opacity(0.045)
    static let hairline = Color.white.opacity(0.08)
    static let dim = Color.white.opacity(0.45)

    /// Colour for a cents deviation: green inside tolerance, blending to blue (flat) / red (sharp).
    static func color(cents: Double, tolerance: Double) -> Color {
        let a = abs(cents)
        if a <= tolerance { return inTune }
        let t = min(1, (a - tolerance) / 20)
        let target = cents < 0 ? flat : sharp
        return inTune.mix(with: target, by: 0.35 + 0.65 * t)
    }

    static var background: some View {
        ZStack {
            ink
            RadialGradient(
                colors: [Color(.displayP3, red: 0.2, green: 0.14, blue: 0.06).opacity(0.85), .clear],
                center: UnitPoint(x: 0.35, y: 0.25), startRadius: 0, endRadius: 900)
        }
        .ignoresSafeArea()
    }
}

struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.6)
                    .foregroundStyle(Theme.dim)
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline))
    }
}

func formatCents(_ c: Double) -> String {
    let r = Int(c.rounded())
    return r == 0 ? "0¢" : String(format: "%+d¢", r)
}
