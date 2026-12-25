import SwiftUI
import UIKit

/// A heading that never breaks inside a word. "Waarschuwingssignalen" is wider than the screen at the largest text
/// sizes, and would lose its last letters to the next line. The letters shrink just enough for the longest word.
struct Heading: View {
    private let text: String
    private let weight: Font.Weight
    @ScaledMetric private var size: CGFloat
    @State private var width: CGFloat = 0

    init(_ text: String, size: CGFloat, weight: Font.Weight = .semibold, relativeTo style: Font.TextStyle = .body) {
        self.text = text
        self.weight = weight
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
    }

    var body: some View {
        Text(text)
            .font(.system(size: Self.fit(text, size: size, weight: weight, width: width), weight: weight))
            .foregroundStyle(Color.ink)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// The size at which the longest word fits in the width, never under half of what was asked for.
    static func fit(_ text: String, size: CGFloat, weight: Font.Weight, width: CGFloat) -> CGFloat {
        guard width > 0, breaksAtSpaces(text) else { return size }
        let font = UIFont.systemFont(ofSize: size, weight: weight == .bold ? .bold : weight == .medium ? .medium : .semibold)
        let widest = text.split(whereSeparator: \.isWhitespace).map { (String($0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        // A little room: the letters of a smaller size are spaced a little wider.
        return widest > width ? max(size * width / widest * 0.97, size / 2) : size
    }

    /// Thai, Chinese, Japanese and Korean lines can break between letters, and have few spaces or none.
    private static func breaksAtSpaces(_ text: String) -> Bool {
        !text.unicodeScalars.contains { (0x0E00...0x109F).contains($0.value) || (0x1100...0x11FF).contains($0.value) || (0x1780...0x17FF).contains($0.value) || (0x2E80...0xD7FF).contains($0.value) }
    }
}

/// The name of something a row opens, with the arrow at its end. At the largest text sizes the row's icon goes
/// above the name, and the arrow beside the icon, which leaves the whole width to the name.
struct HeadingRow: View {
    private let text: String
    private let weight: Font.Weight
    private let icon: String?

    init(_ text: String, weight: Font.Weight = .semibold, icon: String?) {
        self.text = text
        self.weight = weight
        self.icon = icon
    }

    var body: some View {
        if let icon {
            VStack(alignment: .leading, spacing: 8) {
                HStack { LineIcon(icon); Spacer(); RowArrow() }
                Heading(text, size: 18, weight: weight)
            }
        } else {
            HStack { Heading(text, size: 18, weight: weight); RowArrow() }
        }
    }
}
