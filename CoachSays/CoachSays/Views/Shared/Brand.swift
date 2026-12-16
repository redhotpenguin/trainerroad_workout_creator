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
