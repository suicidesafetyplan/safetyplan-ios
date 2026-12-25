import SwiftUI

extension View {
    /// The system font at a size from the design, growing with the person's text size.
    func type(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> some View {
        modifier(ScaledType(size: size, weight: weight, design: .default, style: style))
    }

    /// The person's own words: New York, or the system font for a script New York doesn't have.
    func ownWords(_ text: String, _ size: CGFloat = 18.5, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> some View {
        modifier(ScaledType(size: size, weight: weight, design: OwnWords.hasSerif(text) ? .serif : .default, style: style))
    }
}

private struct ScaledType: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View { content.font(.system(size: size, weight: weight, design: design)) }
}

nonisolated enum OwnWords {
    /// Whether every letter is Latin, Greek or Cyrillic, the scripts New York covers. One word in another
    /// script puts the whole entry in the system font, so that a line never mixes two typefaces.
    static func hasSerif(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { scalar in
            guard scalar.properties.isAlphabetic else { return true }
            return switch scalar.value {
            case ..<0x0530, 0x1C80...0x1C8F, 0x1D00...0x1FFF, 0x2070...0x218F, 0x2C60...0x2C7F, 0x2DE0...0x2DFF,
                 0xA640...0xA69F, 0xA720...0xA7FF, 0xAB30...0xAB6F, 0xFB00...0xFB06: true
            default: false
            }
        }
    }
}

extension String {
    /// Keeps a phone number or a name in one piece, in its own direction, inside text that runs the other way.
    nonisolated var isolated: String { "\u{2068}\(self)\u{2069}" }
}

/// Text from `shared/strings/en.json` by a key put together in code, with its placeholders filled in.
nonisolated func localized(_ key: String, _ values: any CVarArg...) -> String {
    let text = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
    return values.isEmpty ? text : withVaList(values) { NSString(format: text, locale: Locale.current, arguments: $0) as String }
}
