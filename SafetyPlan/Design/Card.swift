import SwiftUI

extension View {
    /// The rounded surface everything sits on.
    func card(radius: CGFloat = Metrics.cardRadius) -> some View {
        background(Color.card, in: .rect(cornerRadius: radius, style: .continuous))
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
    }

    /// Keeps a screen's content from getting too wide to read on iPad and in landscape.
    func readableWidth() -> some View {
        frame(maxWidth: Metrics.readableWidth).frame(maxWidth: .infinity)
    }
}

extension View {
    /// Cancel, Save and "Get help now" stay while the page scrolls or someone types. iOS 27 would hide the whole bar.
    @ViewBuilder func keepsBar() -> some View {
        if #available(iOS 27, *) { toolbarMinimizationBehavior(.never, for: .navigationBar) } else { self }
    }
}

/// A scrolling screen of cards on the page color.
struct CardPage<Content: View>: View {
    /// The large title of a tab's first screen.
    var title: LocalizedStringKey?
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        // The system's large title keeps to the edge of a wide screen, far from the cards in the middle. There the
        // title is on the page itself, in line with them.
        let ownsTitle = title != nil && width == .regular && height != .compact
        page(ownsTitle ? title : nil)
            .navigationTitle(title ?? "", if: title != nil, isLarge: !ownsTitle)
    }

    private func page(_ title: LocalizedStringKey?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                if let title {
                    Text(title).type(34, .bold, relativeTo: .largeTitle).foregroundStyle(Color.ink)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, 4).padding(.top, 4)
                }
                content
            }
                .padding(.horizontal, Metrics.margin)
                .padding(.bottom, 24)
                .readableWidth()
        }
        .background(Color.page.ignoresSafeArea())
        #if DEBUG
        // `-spEnd` starts at the end of the page, for pictures.
        .defaultScrollAnchor(ProcessInfo.processInfo.arguments.contains("-spEnd") ? .bottom : nil)
        #endif
    }
}

private extension View {
    @ViewBuilder func navigationTitle(_ title: LocalizedStringKey, if has: Bool, isLarge: Bool) -> some View {
        if has {
            navigationTitle(title)
                .navigationBarTitleDisplayMode(isLarge ? .large : .inline)
                // Not in the bar as well.
                .toolbar { if !isLarge { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } } }
        } else {
            self
        }
    }
}

/// The small heading above a card.
struct SmallHeading: View {
    let text: String

    var body: some View {
        Text(text).type(15, .semibold).foregroundStyle(Color.quiet)
            .accessibilityAddTraits(.isHeader)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, -4)
    }
}

/// The line between two rows of a card.
struct RowLine: View {
    var inset: CGFloat = 0

    var body: some View {
        Color.hairline.frame(height: 0.7).padding(.leading, inset).accessibilityHidden(true)
    }
}

/// A plain line icon that grows with the text. Nothing behind it.
struct LineIcon: View {
    let name: String
    @ScaledMetric private var size: CGFloat

    init(_ name: String, size: CGFloat = 27) {
        self.name = name
        _size = ScaledMetric(wrappedValue: size)
    }

    var body: some View {
        // At the largest sizes an icon as tall as the letters would crowd the words out.
        Image(name).resizable().frame(width: min(size, 44), height: min(size, 44))
            .foregroundStyle(Color.action).accessibilityHidden(true)
    }
}

/// The small arrow at the end of a row that opens something.
struct RowArrow: View {
    var body: some View {
        Image(systemName: "chevron.forward").imageScale(.small).foregroundStyle(Color.quiet).accessibilityHidden(true)
    }
}

/// Something the person should know: a title, what it means, and what they can do.
struct NoticeCard<Actions: View>: View {
    let title: String
    var text = ""
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).type(17, .semibold).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            if !text.isEmpty { Text(text).type(16).foregroundStyle(Color.quiet) }
            FlowLayout(spacing: 24, lineSpacing: 0) { actions }
                .buttonStyle(TextButtonStyle())
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 4)
        .card()
    }
}
