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

extension DFAAlpha1.Zone {
    /// Data colors for the α1 zones: easy (Zone 2 blue), between the
    /// thresholds (yellow), at or above AnT (orange).
    var color: Color {
        switch self {
        case .belowAerobicThreshold: .blue
        case .betweenThresholds: .brandYellow
        case .aboveAnaerobicThreshold: .orange
        }
    }
}

extension WPrimeZone {
    /// Same colors as the W′ tile: yellow while fresh, white digging in,
    /// red on the limit.
    var color: Color {
        switch self {
        case .fresh: .brandYellow
        case .digging: .white
        case .limit: .red
        }
    }
}

/// The in-app logo: a jersey-yellow speech bubble saying COACH / SAYS in
/// black, both words the same size, the bubble as wide as COACH needs.
/// `size` is its height (tail included); the width follows (about 1.6×).
/// No tile: it reads on the black ride screen and on light lists alike.
/// (The home-screen icon is `tools/make_app_icon.py`.)
struct CoachSaysIcon: View {
    var size: CGFloat = 28

    var body: some View {
        let bodyHeight = size * 0.8
        VStack(spacing: -size * 0.035) {
            Text("COACH")
            Text("SAYS")
        }
        .font(.system(size: size * 0.29, weight: .black))
        .foregroundStyle(Color.brandBlack)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, size * 0.16)
        .frame(height: bodyHeight)
        .background(SpeechBubble(tailHeight: size * 0.2).fill(Color.brandYellow))
        .padding(.bottom, size * 0.2)
        .accessibilityElement()
        .accessibilityLabel("Coach Says")
    }
}

/// A rounded bubble filling its frame, with a tail below its lower left
/// that reaches `tailHeight` past the bottom edge.
private struct SpeechBubble: Shape {
    var tailHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        let h = rect.height
        var p = Path()
        p.addRoundedRect(in: rect, cornerSize: CGSize(width: h * 0.3, height: h * 0.3), style: .continuous)
        let x = rect.minX + h * 0.42
        p.move(to: CGPoint(x: x, y: rect.maxY - 1))
        p.addLine(to: CGPoint(x: x + h * 0.36, y: rect.maxY - 1))
        p.addLine(to: CGPoint(x: x - h * 0.05, y: rect.maxY + tailHeight))
        p.closeSubpath()
        return p
    }
}

#Preview {
    VStack(spacing: 20) {
        HStack(spacing: 20) {
            CoachSaysIcon(size: 28)
            CoachSaysIcon(size: 64)
            CoachSaysIcon(size: 160)
        }
        .padding()
        HStack(spacing: 20) {
            CoachSaysIcon(size: 28)
            CoachSaysIcon(size: 64)
            CoachSaysIcon(size: 160)
        }
        .padding()
        .background(Color.brandBlack)
    }
}

/// A lit match: wooden stick, red head, flame. For W′ "matches burned".
struct MatchIcon: View {
    /// Height in points.
    var size: CGFloat = 14

    var body: some View {
        ZStack(alignment: .top) {
            Capsule()
                .fill(Color(red: 0.89, green: 0.74, blue: 0.52))
                .frame(width: size * 0.13, height: size * 0.6)
                .offset(y: size * 0.4)
            Ellipse()
                .fill(Color(red: 0.85, green: 0.15, blue: 0.12))
                .frame(width: size * 0.24, height: size * 0.3)
                .offset(y: size * 0.27)
            Image(systemName: "flame.fill")
                .font(.system(size: size * 0.36))
                .foregroundStyle(.orange)
        }
        .frame(width: size * 0.45, height: size, alignment: .top)
        .rotationEffect(.degrees(18))
        .accessibilityHidden(true)
    }
}
