import Foundation

/// Opening hours in the file look like "Mon–Fri 08:00–20:00, Sat 08:00–16:00". This puts the reader's own
/// short day names in and leaves the rest as it is. Anything in another form is shown unchanged.
nonisolated enum CrisisHours {
    private static let days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    /// `locale` is the app's language, not the phone's region.
    static func display(_ hours: String, locale: Locale = .appLanguage) -> String {
        let day = "(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)", time = "[0-9]{2}:[0-9]{2}(?:–[0-9]{2}:[0-9]{2})?"
        let part = "(?:\(day)(?:–\(day))?|\(time))"
        guard hours.range(of: "^\(part)(?:(?:, |; | )\(part))*$", options: .regularExpression) != nil else { return hours }

        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let names = calendar.shortStandaloneWeekdaySymbols
        guard names.count == days.count else { return hours }
        let isRightToLeft = locale.language.characterDirection == .rightToLeft

        var result = hours
        if isRightToLeft {
            // "09:00–24:00" would turn around in Arabic text. Keep each time range left to right.
            result = result.replacingOccurrences(of: time, with: "\u{2066}$0\u{2069}", options: .regularExpression)
        }
        // One pass over the English names, so that a translated name is never replaced again.
        var output = "", rest = Substring(result)
        while !rest.isEmpty {
            if let index = days.firstIndex(where: { rest.hasPrefix($0) }) {
                output += isRightToLeft ? "\u{2068}\(names[index])\u{2069}" : names[index]
                rest = rest.dropFirst(3)
            } else {
                output.append(rest.removeFirst())
            }
        }
        return output
    }
}

nonisolated extension Locale {
    /// The language the app is shown in, which can differ from the phone's.
    static var appLanguage: Locale { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en") }
}
