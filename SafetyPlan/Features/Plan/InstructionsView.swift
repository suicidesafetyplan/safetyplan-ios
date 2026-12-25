import SwiftUI

/// How to use the plan and how to fill it in, with the privacy policy and the version at the end.
struct InstructionsView: View {
    @Environment(\.dismiss) private var dismiss
    static let privacyPolicy = URL(string: "https://suicidesafetyplan.app/privacy.html")!

    var body: some View {
        NavigationStack {
            CardPage(spacing: 0) {
                Text("instructions.intro").modifier(Paragraph()).padding(.top, 8)
                Text("instructions.useTitle").modifier(Heading())
                Text("instructions.useText").modifier(Paragraph())
                Text("instructions.fillTitle").modifier(Heading())
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(["therapist", "line", "alone"], id: \.self) { way in
                        if way != "therapist" { RowLine(inset: 18) }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(localized("instructions.\(way)Title")).type(18, .semibold).foregroundStyle(Color.ink)
                                .accessibilityAddTraits(.isHeader)
                            Text(localized("instructions.\(way)Text")).type(17).foregroundStyle(Color.ink).lineSpacing(3)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18).padding(.vertical, 16)
                    }
                }
                .card()
                .padding(.top, 6)
                VStack(spacing: 0) {
                    LinkButton(url: Self.privacyPolicy) {
                        Text("common.privacyPolicy").type(15).foregroundStyle(Color.quiet).underline().frame(minHeight: 44)
                    }
                    .buttonStyle(RowButtonStyle())
                    .accessibilityHint(Text("guide.opensBrowser"))
                    Text(localized("common.version", AppInfo.shortVersion)).type(15).foregroundStyle(Color.quiet)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 16)
            }
            .keepsBar()
            .navigationTitle("instructions.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { DoneButton { dismiss() } } }
        }
    }

    private struct Heading: ViewModifier {
        func body(content: Content) -> some View {
            content.type(22, .bold, relativeTo: .title2).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6).padding(.top, 24).padding(.bottom, 6)
        }
    }

    private struct Paragraph: ViewModifier {
        func body(content: Content) -> some View {
            content.type(17).foregroundStyle(Color.ink).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
        }
    }
}
