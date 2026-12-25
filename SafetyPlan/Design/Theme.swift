import SwiftUI
import UIKit

/// The app's colors, light and dark: one family of blues plus neutrals. Red is only for the emergency number.
extension Color {
    /// Behind everything.
    static let page = Color("LaunchBackground")
    /// Links, icons and outlines.
    static let action = Color("AccentColor")
    static let card = pair(0xFFFFFF, 0x1C2126)
    static let ink = pair(0x17232F, 0xF1F5F8)
    static let quiet = pair(0x55616D, 0xABB5BF)
    /// Main buttons and the helpline card, with white on them.
    static let mainFill = pair(0x1C61AB, 0x2468B5)
    /// Second buttons and example chips.
    static let tonal = pair(0xDBE8F6, 0x1F3A56)
    static let onTonal = pair(0x123F70, 0xD6E8FB)
    static let hairline = pair(0x17232F, 0xFFFFFF, opacity: (0.12, 0.14))
    /// Words on a white button, on the helpline card and on the emergency card. The same in dark mode.
    static let onWhite = pair(0x0F3C70, 0x0F3C70)
    static let emergencyOnWhite = pair(0xB3241B, 0xB3241B)
    /// The smaller emergency numbers, on a card.
    static let emergencyWords = pair(0xB3241B, 0xFF9C93)
    static let emergency = pair(0xC3281E, 0xC9342A)

    private static func pair(_ light: UInt32, _ dark: UInt32, opacity: (Double, Double) = (1, 1)) -> Color {
        // Not tied to the main thread: SwiftUI asks for colors on another one during some animations.
        Color(uiColor: UIColor { @Sendable traits in
            let isDark = traits.userInterfaceStyle == .dark
            let hex = isDark ? dark : light
            return UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: isDark ? opacity.1 : opacity.0)
        })
    }
}

/// Sizes that repeat.
enum Metrics {
    static let cardRadius: CGFloat = 26
    /// Text and cards don't get wider than this on iPad and in landscape.
    static let readableWidth: CGFloat = 680
    static let margin: CGFloat = 16
}
