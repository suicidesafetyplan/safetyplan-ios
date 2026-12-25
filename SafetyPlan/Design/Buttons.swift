import SwiftUI

/// A full-width button: filled for the main action, tonal for the others.
struct WideButtonStyle: ButtonStyle {
    enum Look: Equatable {
        case filled, tonal, outlined
        /// Only words, in the place of a filled button.
        case words
        /// White, with words in the color it sits on.
        case white(Color)
    }
    var look = Look.filled
    var size: CGFloat = 17
    var minHeight: CGFloat = 50

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(WideLabelStyle())
            .type(size, .semibold, relativeTo: size > 18 ? .title : .body)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .foregroundStyle(colors.words)
            .background(colors.fill, in: shape)
            .overlay { if look == .outlined { shape.strokeBorder(Color.action, lineWidth: 1.5) } }
            .contentShape(shape)
            .modifier(Pressed(isPressed: configuration.isPressed))
    }

    private var colors: (words: Color, fill: Color) {
        switch look {
        case .filled: (.white, .mainFill)
        case .tonal: (.onTonal, .tonal)
        case .outlined, .words: (.action, .clear)
        case .white(let color): (color, .white)
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: minHeight / 2, style: .continuous) }
}

private struct WideLabelStyle: LabelStyle {
    @Environment(\.dynamicTypeSize) private var typeSize

    func makeBody(configuration: Configuration) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 9))
        layout {
            configuration.icon.accessibilityHidden(true)
            configuration.title
        }
    }
}

/// Words that act: "Try again", "Change".
struct TextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.type(17, .semibold).foregroundStyle(Color.action)
            .frame(minHeight: 44).contentShape(.rect)
            .modifier(Pressed(isPressed: configuration.isPressed))
    }
}

/// A row that dims when touched and otherwise looks like its content.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).modifier(Pressed(isPressed: configuration.isPressed))
    }
}

/// A round outlined button with an icon, for Call and Text.
struct RoundButtonStyle: ButtonStyle {
    @ScaledMetric private var size: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        let side = min(max(size, 44), 72)
        configuration.label.labelStyle(.iconOnly)
            .font(.system(size: side * 0.42, weight: .medium))
            .foregroundStyle(Color.action)
            .frame(width: side, height: side)
            .overlay { Circle().strokeBorder(Color.action, lineWidth: 1.5) }
            .contentShape(.circle)
            .modifier(Pressed(isPressed: configuration.isPressed))
    }
}

private struct Pressed: ViewModifier {
    let isPressed: Bool
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View { content.opacity(!isEnabled ? 0.45 : isPressed ? 0.6 : 1) }
}

/// Save in a bar: filled, and real glass where the system has it.
struct SaveButton: View {
    let action: () -> Void

    var body: some View {
        if #available(iOS 26, *) {
            Button("common.save", action: action).buttonStyle(.glassProminent).tint(Color.mainFill).keyboardShortcut("s")
        } else {
            Button("common.save", action: action).fontWeight(.semibold).keyboardShortcut("s")
        }
    }
}

/// Examples to tap. Each adds itself.
struct ExampleChips: View {
    let examples: [String]
    let add: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 8, lineSpacing: 8) {
            ForEach(examples, id: \.self) { example in
                Button { add(example) } label: {
                    Text(example).ownWords(example, 17).foregroundStyle(Color.onTonal)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 18).padding(.vertical, 9)
                        .frame(minHeight: 48)
                        .background(Color.tonal, in: .rect(cornerRadius: 24, style: .continuous))
                }
                .buttonStyle(RowButtonStyle())
            }
        }
    }
}

/// Puts views side by side and starts a new line when one doesn't fit. Like colors, not tied to the main thread.
nonisolated struct FlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let places = arrange(subviews, width: bounds.width).frames
        for (view, frame) in zip(subviews, places) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { (x, y, line) = (0, y + line + lineSpacing, 0) }
            frames.append(CGRect(x: x, y: y, width: min(size.width, width), height: size.height))
            line = max(line, size.height)
            widest = max(widest, x + size.width)
            x += size.width + spacing
        }
        return (frames, CGSize(width: min(widest, width), height: y + line))
    }
}

/// Something to add: a plus or a pencil and a few words. For a button.
struct SuggestionLabel: View {
    let icon: String
    let text: String
    let isOwn: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).type(18, .medium).accessibilityHidden(true)
            Text(text).ownWords(text, 17).multilineTextAlignment(.leading).padding(.vertical, 6)
        }
        .foregroundStyle(Color.action)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
    }
}
