import Foundation

/// What Crisis shows for one country.
nonisolated struct CrisisHelp: Equatable, Sendable {
    /// The entry in the file ("GB", "BE-nl"). Nil when the country isn't in it.
    var entry: String?
    /// The country, for its name and for the choice in use. Nil when it isn't known (`country.choose`).
    var country: String?
    /// The first is for the main button. Empty when the country has none, or isn't in the file.
    var emergency: [EmergencyNumber] = []
    /// The helpline card. Always a line for everyone that a button can open.
    var main: CrisisLine?
    /// The text card, when there is a text line besides `main`.
    var text: CrisisLine?
    /// The rest, in the file's order. Always label a line's audience. Some are dialed by hand.
    var others: [CrisisLine] = []

    /// Show the findahelpline.com link, because there is no helpline for everyone here.
    var showsFindAHelpline: Bool { main == nil }

    static let findAHelplineURL = URL(string: "https://findahelpline.com")!

    /// What each card on Crisis holds. "Call 988" and "Text 988" reach the same service, so they are on one card.
    struct Cards: Equatable, Sendable {
        /// `main`, then the other ways to reach it.
        var main: [CrisisLine] = []
        /// The first text line of another service, then the other ways to reach that one.
        var text: [CrisisLine] = []
        /// More helplines.
        var more: [CrisisLine] = []
    }

    var cards: Cards {
        var rest = [text].compactMap(\.self) + others
        func card(_ first: CrisisLine?) -> [CrisisLine] {
            guard let first else { return [] }
            let ways = rest.filter { $0 != first && $0.isSameService(as: first) }
            rest.removeAll { $0 == first || ways.contains($0) }
            return [first] + ways
        }
        let mainCard = card(main)
        let textCard = card(rest.first { $0.kind == .text && $0.audience == .everyone })
        return Cards(main: mainCard, text: textCard, more: rest)
    }
}

private extension CrisisLine {
    /// Another way to reach the same service, with the same small print: one that has other hours needs its own.
    nonisolated func isSameService(as other: CrisisLine) -> Bool {
        name == other.name && audience == other.audience && !isDialedByHand && type == other.type && isFree == other.isFree
            && isOpen24h == other.isOpen24h && hours == other.hours && languages == other.languages
    }
}

/// Decides which country's numbers to show. Never another country's: a country without a line gets its own
/// emergency number and the findahelpline.com link, and one that isn't in the file gets only the link.
nonisolated enum CrisisResolver {
    /// - Parameters:
    ///   - chosen: what the person picked, an entry id or a country code. It wins.
    ///   - region: the phone's region.
    ///   - languages: the phone's languages, used only between entries of the same country.
    static func resolve(chosen: String?, region: String?, languages: [String], in file: CrisisFile) -> CrisisHelp {
        let chosen = chosen.flatMap { PlanText.isBlank($0) ? nil : $0 }
        if let chosen, let entry = file.entry(id: chosen) { return help(for: entry) }
        // "BE-de" may be gone from a newer file. Belgium isn't.
        guard let country = (chosen.map { String($0.prefix(2)) } ?? region).flatMap(countryCode) else { return CrisisHelp() }
        guard let entry = entry(for: country, languages: languages, in: file) else { return CrisisHelp(country: country) }
        return help(for: entry)
    }

    private static func entry(for country: String, languages: [String], in file: CrisisFile) -> CrisisCountry? {
        let entries = file.entries(in: country)
        for language in languages {
            let code = Locale.Language(identifier: language).languageCode?.identifier
            if let match = entries.first(where: { $0.language != nil && $0.language == code }) { return match }
        }
        return entries.first { $0.language == nil } ?? entries.first { $0.language == "fr" } ?? entries.first
    }

    private static func help(for entry: CrisisCountry) -> CrisisHelp {
        var others = entry.lines
        func take(_ isWanted: (CrisisLine) -> Bool) -> CrisisLine? {
            others.firstIndex { $0.audience == .everyone && !$0.isDialedByHand && isWanted($0) }.map { others.remove(at: $0) }
        }
        let main = take { _ in true }
        let text = take { $0.kind == .text }
        return CrisisHelp(entry: entry.id, country: entry.region, emergency: entry.emergency, main: main, text: text, others: others)
    }

    /// The uppercase code if it is a real country.
    static func countryCode(_ code: String) -> String? {
        let code = code.uppercased()
        return countries.contains(code) ? code : nil
    }

    /// Every country, by code.
    static let countries: Set<String> = Set(Locale.Region.isoRegions.map(\.identifier).filter { $0.wholeMatch(of: /[A-Z]{2}/) != nil })
        .subtracting(["EU", "EZ", "UN", "QO", "ZZ", "XA", "XB", "AQ", "BV", "HM", "CP", "CQ"])
}

/// Which country a time zone is in, to notice that someone is abroad without using their location.
nonisolated struct TimeZoneCountries: Sendable {
    /// Zone name to country. A second country is one whose phones use that zone too.
    private let countries: [String: [String]]

    init(bundle: Bundle = .main) {
        let data = bundle.url(forResource: "time-zones", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        countries = data.flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:]
    }

    /// The country to ask about ("Are you in Spain?"), or nil. Only a country with numbers to switch to, and
    /// only one that hasn't been asked about before.
    func suggestion(zone: String, current: String?, asked: Set<String>, in file: CrisisFile) -> String? {
        guard let candidates = countries[zone], let country = candidates.first else { return nil }
        if let current, candidates.contains(current) { return nil }
        guard !asked.contains(country), !file.entries(in: country).isEmpty else { return nil }
        return country
    }
}
