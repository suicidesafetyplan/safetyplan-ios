import Foundation
import Testing
import UIKit
@testable import SafetyPlan

/// The shortcuts on the app icon.
struct WaysInTests {
    @Test func iconShortcutsOpenTheirTab() throws {
        let items = try #require(Bundle.main.object(forInfoDictionaryKey: "UIApplicationShortcutItems") as? [[String: String]])
        #expect(items.map { $0["UIApplicationShortcutItemType"] } == ["plan", "crisis"])
        #expect(items.compactMap { $0["UIApplicationShortcutItemTitle"] }.map { Bundle.main.localizedString(forKey: $0, value: nil, table: "InfoPlist") } == ["Plan", "Call or text"])
        let router = AppModel.shared.router
        #expect(SceneDelegate.open(UIApplicationShortcutItem(type: "crisis", localizedTitle: "")) && router.tab == .crisis)
        #expect(SceneDelegate.open(UIApplicationShortcutItem(type: "plan", localizedTitle: "")) && router.tab == .plan)
        #expect(!SceneDelegate.open(UIApplicationShortcutItem(type: "other", localizedTitle: "")))
    }
}
