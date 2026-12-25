import UIKit

/// The two shortcuts on the app icon ("Plan", "Call or text"). They are in Info.plist, so they are there before the
/// first launch. The type is the name of a tab.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        // The app wasn't running.
        if let item = options.shortcutItem { SceneDelegate.open(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem) async -> Bool {
        Self.open(item)
    }

    @discardableResult
    static func open(_ item: UIApplicationShortcutItem) -> Bool {
        guard AppRouter.Tab(rawValue: item.type) != nil else { return false }
        AppModel.shared.open(URL(string: "safetyplan://\(item.type)")!)
        return true
    }
}
