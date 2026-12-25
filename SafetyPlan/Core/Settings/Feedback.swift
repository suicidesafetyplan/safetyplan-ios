import Foundation
import UIKit

/// "Wrong number or missing plan? Tell us": an email to the makers of the app, sent by the person.
/// It holds the app version, the device and the country, and never anything from the plan.
enum Feedback {
    static let email = "support@inquiryhealth.com"

    /// `country` is a `CrisisHelp.entry` or country code.
    static func url(country: String?, version: String = AppInfo.version, device: String = AppInfo.device) -> URL {
        // In English, for the people who read it.
        let name = country.map { "\(CrisisModel.name(of: $0, locale: Locale(identifier: "en"))) [\($0)]" } ?? "-"
        let body = localized("feedback.body", version, device, name)
        func encoded(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: .asciiLettersAndDigits) ?? "" }
        return URL(string: "mailto:\(email)?subject=\(encoded(localized("feedback.subject")))&body=\(encoded(body))")!
    }
}

enum AppInfo {
    /// "2.0.0"
    static var shortVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    /// "2.0.0 (10)"
    static var version: String { "\(shortVersion) (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))" }

    /// "iPhone18,3, iOS 26.2"
    static var device: String {
        var system = utsname()
        uname(&system)
        let machine = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine
        return "\(model), \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
    }
}

private extension CharacterSet {
    static let asciiLettersAndDigits = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
}
