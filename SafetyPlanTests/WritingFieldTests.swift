import SwiftUI
import Testing
import UIKit
@testable import SafetyPlan

/// The field in a real window. During an update of the screen a binding gives the value the update began with, which
/// can be older than what has been typed since.
struct WritingFieldTests {
    @Observable final class Words {
        var live = ""
        var redraws = 0
        @ObservationIgnored var old: String?
    }

    private struct Screen: View {
        let words: Words

        var body: some View {
            let _ = words.redraws
            WritingField(text: Binding { words.old ?? words.live } set: { words.live = $0 }, isWriting: .constant(true), label: "Field")
        }
    }

    private func show(_ words: Words) async throws -> (window: UIWindow, field: GrowingTextView) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Screen(words: words))
        window.makeKeyAndVisible()
        for _ in 0..<100 {
            if let field = Self.field(in: window), field.isFirstResponder { return (window, field) }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw CancellationError()
    }

    private static func field(in view: UIView) -> GrowingTextView? {
        (view as? GrowingTextView) ?? view.subviews.lazy.compactMap { field(in: $0) }.first
    }

    @Test func aLateUpdateNeverUndoesTyping() async throws {
        let words = Words(), (window, field) = try await show(words)
        defer { window.isHidden = true }
        field.insertText("S")
        field.insertText("o")
        #expect(words.live == "So")
        words.old = "S"
        words.redraws += 1
        window.rootViewController?.view.setNeedsLayout()
        window.layoutIfNeeded()
        words.old = nil
        try await Task.sleep(for: .milliseconds(200))
        #expect(field.text == "So" && words.live == "So")
        field.insertText("m")
        #expect(words.live == "Som")
    }

    @Test func showsWhatTheAppChanges() async throws {
        let words = Words(), (window, field) = try await show(words)
        defer { window.isHidden = true }
        field.insertText("Tea")
        words.live = ""
        try await Task.sleep(for: .milliseconds(200))
        #expect(field.text.isEmpty)
    }

    /// Japanese and Chinese: Add takes the word being composed, and the field can be cleared.
    @Test func aWordBeingComposedIsTakenOnce() async throws {
        let words = Words(), (window, field) = try await show(words)
        defer { window.isHidden = true }
        field.setMarkedText("さんぽ", selectedRange: NSRange(location: 3, length: 0))
        #expect(field.markedTextRange != nil)
        UIApplication.shared.sendAction(#selector(GrowingTextView.finishWord), to: nil, from: nil, for: nil)
        #expect(words.live == "さんぽ" && field.markedTextRange == nil && field.isFirstResponder)
        words.live = ""
        try await Task.sleep(for: .milliseconds(200))
        #expect(field.text.isEmpty && words.live.isEmpty)
    }

    /// Setup itself: a letter right after Return starts a new entry, and turning the phone keeps the cursor and the words.
    @Test func setupKeepsLinesApartAndTheCursorWhenTurned() async throws {
        let sandbox = try Sandbox(), settings = AppSettings(defaults: sandbox.defaults)
        let app = AppModel(settings: settings, plan: sandbox.store(load: false), drafts: DraftStore(folder: sandbox.plan),
                           crisis: CrisisModel(settings: settings, library: CrisisLibrary(folder: sandbox.url), phone: { ("US", "America/New_York") },
                                               fetch: { throw URLError(.notConnectedToInternet) }),
                           importer: LegacyImporter(defaults: LegacyDefaults(sandbox.defaults), databaseURL: sandbox.database,
                                                    recordFolder: sandbox.plan, workFolder: sandbox.temporary))
        app.start()
        settings.setup = .inProgress(step: 1)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        let host = UIHostingController(rootView: SetupView(model: app).environment(app))
        window.rootViewController = host
        window.makeKeyAndVisible()
        try await Task.sleep(for: .milliseconds(500))
        let field = try #require(Self.field(in: window))
        field.becomeFirstResponder()

        field.insertText("Hi")
        #expect(field.delegate?.textView?(field, shouldChangeTextIn: field.selectedRange, replacementText: "\n") == false)
        field.insertText("S")
        field.insertText("o")
        try await Task.sleep(for: .milliseconds(300))
        #expect(app.plan.items(in: .warningSigns).map(\.text) == ["Hi"] && field.text == "So")

        for size in [UIUserInterfaceSizeClass.compact, .regular] {
            host.traitOverrides.verticalSizeClass = size
            try await Task.sleep(for: .milliseconds(300))
            #expect(field.window != nil && field.isFirstResponder && field.text == "So")
        }
    }
}
