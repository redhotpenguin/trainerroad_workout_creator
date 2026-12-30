import WorkoutCore
import SwiftUI

/// "Yellow jersey" palette. Defined in Assets.xcassets; `AccentColor` is the
/// app-wide accent (deeper gold in light mode so it reads on white, jersey
/// yellow in dark mode). Power-zone colors are data colors and stay separate.
/// Red is reserved for errors and destructive actions.
extension Color {
    /// Jersey yellow (#FFD100). Use as a fill with black text on it; don't
    /// use it for text on a light background.
    static let brandYellow = Color("BrandYellow")
    /// Near-black (#0B0B0B): ride screen background, text on yellow.
    static let brandBlack = Color("BrandBlack")
    /// Raised surfaces (cards, tiles).
    static let brandSurface = Color("BrandSurface")
}

/// The app icon drawn in SwiftUI (same geometry as `tools/make_app_icon.py`):
/// a black "COACH SAYS" speech bubble on a jersey-yellow rounded square. It
/// reads on light and dark backgrounds and in the black ride-summary card.
struct CoachSaysIcon: View {
    var size: CGFloat = 28

    var body: some View {
        let u = size / 1024
        ZStack {
            RoundedRectangle(cornerRadius: 230 * u, style: .continuous)
                .fill(Color.brandYellow)
            SpeechBubble()
                .fill(Color.brandBlack)
                .frame(width: size, height: size)
            VStack(spacing: 34 * u) {
                Text("COACH")
                Text("SAYS")
            }
            .font(.system(size: 205 * u, weight: .black))
            .foregroundStyle(Color.brandYellow)
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .frame(width: 614 * u)
            .position(x: 512 * u, y: 470 * u)
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Coach Says")
    }
}

/// The bubble and its tail, in a 1024-unit square.
private struct SpeechBubble: Shape {
    func path(in rect: CGRect) -> Path {
        let u = rect.width / 1024
        var p = Path()
        p.addRoundedRect(in: CGRect(x: 130 * u, y: 200 * u, width: 764 * u, height: 540 * u),
                         cornerSize: CGSize(width: 150 * u, height: 150 * u), style: .continuous)
        p.move(to: CGPoint(x: 250 * u, y: 700 * u))
        p.addLine(to: CGPoint(x: 420 * u, y: 700 * u))
        p.addLine(to: CGPoint(x: 215 * u, y: 880 * u))
        p.closeSubpath()
        return p
    }
}

#Preview {
    HStack(spacing: 20) {
        CoachSaysIcon(size: 28)
        CoachSaysIcon(size: 64)
        CoachSaysIcon(size: 180)
    }
    .padding()
}
