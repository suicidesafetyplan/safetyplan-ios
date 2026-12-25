import SwiftUI

/// The list of pages.
struct GuideView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let guide = Guide.current

    var body: some View {
        CardPage(title: "guide.title") {
            VStack(spacing: 0) {
                ForEach(guide.articles) { article in
                    if article != guide.articles.first { RowLine(inset: typeSize.isAccessibilitySize ? 20 : 60) }
                    NavigationLink(value: article) { row(article) }.buttonStyle(RowButtonStyle())
                }
            }
            .card()
        }
        .navigationDestination(for: GuideArticle.self) { GuideArticleView(article: $0) }
    }

    private func row(_ article: GuideArticle) -> some View {
        let isLarge = typeSize.isAccessibilitySize
        return HStack(spacing: 16) {
            if !isLarge { LineIcon(Self.icon(article.id), size: 26) }
            HeadingRow(article.title, weight: .medium, icon: isLarge ? Self.icon(article.id) : nil)
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .frame(minHeight: 64)
    }

    static func icon(_ id: String) -> String {
        switch id {
        case "coping": "section-coping"
        case "environment": "section-environment"
        case "safetyPlan": "tab-plan"
        case "recovering", "suicidePrevention", "resources": "guide-\(id)"
        default: "guide-overview"
        }
    }
}

/// One page.
struct GuideArticleView: View {
    let article: GuideArticle
    @Environment(AppModel.self) private var model

    var body: some View {
        CardPage(spacing: 0) {
            Text(article.headline).ownWords(article.headline, 32, .semibold, relativeTo: .largeTitle).foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6).padding(.top, 6).padding(.bottom, 12)
            ForEach(Array(article.blocks.enumerated()), id: \.offset) { _, block in view(block) }
        }
        .navigationTitle(article.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func view(_ block: GuideBlock) -> some View {
        switch block {
        case .paragraph(let text):
            words(text).padding(.horizontal, 6).padding(.bottom, 14)
        case .heading(let text):
            Text(text).ownWords(text, 23, .semibold, relativeTo: .title2).foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6).padding(.top, 12).padding(.bottom, 6)
        case .bullets(let items):
            list(items) { _ in "•" }
        case .numbered(let items):
            list(items) { "\(($0 + 1).formatted(.number.locale(.appLanguage)))." }
        case .note(let text):
            Text(text).type(16).foregroundStyle(Color.quiet).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18).card(radius: 22).padding(.vertical, 8)
        case .link(let text, let url):
            LinkButton(url: url) {
                HStack(spacing: 12) {
                    Text(text).type(18).foregroundStyle(Color.action).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.up.forward").type(15, .medium).foregroundStyle(Color.quiet).accessibilityHidden(true)
                }
                .padding(.horizontal, 6).padding(.vertical, 8).frame(minHeight: 48)
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityAddTraits(.isLink)
            .accessibilityHint(Text("guide.opensBrowser"))
        case .openCrisis:
            Button("guide.openCrisis") { model.router.tab = .crisis }
                .buttonStyle(WideButtonStyle())
                .padding(.top, 2).padding(.bottom, 14)
        case .planSection(let section):
            FromYourPlan(section: section)
        }
    }

    private func words(_ text: String) -> some View {
        Text(text).type(18).foregroundStyle(Color.ink).lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func list(_ items: [String], marker: @escaping (Int) -> String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(marker(index)).type(18).foregroundStyle(Color.quiet).monospacedDigit()
                        .accessibilityHidden(marker(index) == "•")
                    words(item)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 6).padding(.bottom, 14)
    }
}

/// What the person wrote in one section. Nothing when it is empty.
private struct FromYourPlan: View {
    let section: PlanSection
    @Environment(AppModel.self) private var model

    var body: some View {
        let items = model.plan.items(in: section)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("guide.fromYourPlan").type(15, .semibold)
                    Text(PlanPart.section(section).title).type(18, .semibold)
                }
                .foregroundStyle(Color.onTonal)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 6)
                ForEach(items) { item in
                    if section == .contacts {
                        ContactRow(contact: item)
                    } else {
                        Text(item.text).ownWords(item.text, 20).foregroundStyle(Color.onTonal)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.vertical, 16)
            .background(Color.tonal, in: .rect(cornerRadius: 28, style: .continuous))
            .padding(.top, 4).padding(.bottom, 14)
        }
    }
}
