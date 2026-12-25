import Foundation
import Observation

/// Everything Crisis and the country list need. Works offline from the first launch.
@Observable
final class CrisisModel {
    private(set) var file: CrisisFile
    /// The phone's region and time zone. `refresh()` reads them again.
    private(set) var region: String?
    private(set) var timeZone: String
    private let settings: AppSettings

    @ObservationIgnored private let library: CrisisLibrary
    @ObservationIgnored private let languages: [String]
    @ObservationIgnored private let timeZones: TimeZoneCountries
    @ObservationIgnored private let phone: () -> (region: String?, timeZone: String)
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let fetch: @Sendable () async throws -> CrisisDownload
    @ObservationIgnored private var isChecking = false

    init(settings: AppSettings, library: CrisisLibrary = CrisisLibrary(), languages: [String] = Locale.preferredLanguages,
         timeZones: TimeZoneCountries = TimeZoneCountries(),
         phone: @escaping () -> (region: String?, timeZone: String) = CrisisModel.thisPhone,
         now: @escaping () -> Date = { Date() },
         fetch: @escaping @Sendable () async throws -> CrisisDownload = { try await CrisisDownload.fetch() }) {
        self.settings = settings
        self.library = library
        self.languages = languages
        self.timeZones = timeZones
        self.phone = phone
        self.now = now
        self.fetch = fetch
        file = library.current()
        (region, timeZone) = phone()
    }

    nonisolated static func thisPhone() -> (region: String?, timeZone: String) {
        NSTimeZone.resetSystemTimeZone()
        return (Locale.autoupdatingCurrent.region?.identifier, TimeZone.current.identifier)
    }

    // MARK: Country

    /// What to show now.
    var help: CrisisHelp { help(for: settings.country) }

    /// What a choice would show. Nil is the phone's own region.
    func help(for choice: String?) -> CrisisHelp {
        CrisisResolver.resolve(chosen: choice, region: region, languages: languages, in: file)
    }

    /// Picks a country: a `CountryChoice.id`, or nil to follow the phone's region.
    func choose(_ id: String?) {
        settings.country = id
        // Someone who has just picked a country doesn't need to be asked whether they are elsewhere.
        if let here = suggestedCountry { settings.askedCountries.insert(here) }
    }

    /// "Are you in Spain?": the country the phone's time zone is in, if it isn't the one in use. Asked once
    /// for each country. Answer with `answerSuggestion`.
    var suggestedCountry: String? {
        timeZones.suggestion(zone: timeZone, current: help.country, asked: settings.askedCountries, in: file)
    }

    func answerSuggestion(_ country: String, switchTo: Bool) {
        settings.askedCountries.insert(country)
        if switchTo { settings.country = country }
    }

    /// Every country for the list, by name in the app's language.
    func countryChoices(locale: Locale = .appLanguage) -> [CountryChoice] {
        let listed = Set(file.countries.map(\.region))
        let choices = file.countries.map { CountryChoice(id: $0.id, name: Self.name(of: $0.id, locale: locale)) }
            + CrisisResolver.countries.subtracting(listed).map { CountryChoice(id: $0, name: Self.name(of: $0, locale: locale)) }
        return choices.sorted { $0.name.compare($1.name, options: [.caseInsensitive, .diacriticInsensitive], locale: locale) == .orderedAscending }
    }

    /// "Spain", or "Belgium (Dutch)" for an entry with a language.
    static func name(of id: String, locale: Locale = .appLanguage) -> String {
        let country = locale.localizedString(forRegionCode: String(id.prefix(2))) ?? id
        guard id.count > 3, let language = locale.localizedString(forLanguageCode: String(id.dropFirst(3))) else { return country }
        return String(format: String(localized: "country.withLanguage"), country, language)
    }

    /// Call when the app comes forward: people travel.
    func refresh() {
        let phone = phone()
        if phone.region != region { region = phone.region }
        if phone.timeZone != timeZone { timeZone = phone.timeZone }
    }

    // MARK: Updates

    /// Looks for the downloaded file again, for when the phone was still locked at launch.
    func reload() {
        if file == library.builtIn { file = library.current() }
    }

    /// Looks for a newer file, at most once a day. Never blocks or shows anything.
    func checkForUpdate() async {
        let today = now()
        if let last = settings.lastLinesCheck, last <= today, today.timeIntervalSince(last) < 86_400 { return }
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        settings.lastLinesCheck = today
        guard let download = try? await fetch(), let new = library.accept(download, inUse: file) else { return }
        file = new
    }
}

nonisolated struct CountryChoice: Identifiable, Hashable, Sendable {
    /// What `CrisisModel.choose` takes.
    var id: String
    var name: String
}
