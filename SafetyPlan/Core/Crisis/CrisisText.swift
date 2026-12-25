import Foundation

/// The words for the hotline file's numbers, in the app's language. Crisis, setup and the PDF use the same ones.
extension EmergencyNumber.Service {
    var title: String {
        switch self {
        case .all: localized("crisis.serviceAll")
        case .police: localized("crisis.servicePolice")
        case .ambulance: localized("crisis.serviceAmbulance")
        case .fire: localized("crisis.serviceFire")
        }
    }
}

/// One emergency button. In Japan 119 is there twice, for an ambulance and for the fire department: that is one
/// button that names both.
struct EmergencyChoice: Identifiable, Equatable {
    var number: EmergencyNumber
    var services: [EmergencyNumber.Service]

    var id: String { number.dial }

    /// Whom the number reaches. Empty when this version doesn't know.
    var title: String { services.map(\.title).asList }

    /// In order of use: the first is the large button.
    static func all(_ numbers: [EmergencyNumber]) -> [EmergencyChoice] {
        numbers.reduce(into: []) { choices, number in
            let services = number.service.map { [$0] } ?? []
            if let same = choices.firstIndex(where: { $0.id == number.dial }) {
                choices[same].services += services.filter { !choices[same].services.contains($0) }
            } else {
                choices.append(EmergencyChoice(number: number, services: services))
            }
        }
    }
}

extension CrisisLine {
    /// What its button says, such as "Text HOME to 741741".
    var actionTitle: String {
        switch (kind, keyword) {
        case (.call, _): localized("crisis.call", display.asNumber)
        case (.text, let word?): localized("crisis.textKeyword", word.isolated, display.asNumber)
        case (.text, nil): localized("crisis.text", display.asNumber)
        case (.whatsapp, let word?): localized("crisis.whatsappKeyword", word.isolated, display.asNumber)
        case (.whatsapp, nil): localized("crisis.whatsapp", display.asNumber)
        // Deaf people reach a service by video there, not in a chat.
        case (.web, _) where audience == .deaf: localized("crisis.openWebsite", (url?.host() ?? display).asNumber)
        case (.web, _): localized("crisis.web")
        }
    }

    var typeTitle: String? {
        switch type {
        case .suicide: localized("crisis.typeSuicide")
        case .mentalHealth: localized("crisis.typeMentalHealth")
        case .general: localized("crisis.typeGeneral")
        case nil: nil
        }
    }

    var audienceTitle: String? {
        switch audience {
        case .youth: localized("crisis.audienceYouth")
        case .veterans: localized("crisis.audienceVeterans")
        case .deaf: localized("crisis.audienceDeaf")
        case .lgbtq: localized("crisis.audienceLgbtq")
        case .everyone, .unknown: nil
        }
    }

    var openingHours: String? {
        isOpen24h == true ? localized("crisis.open24h") : hours.map { localized("crisis.hours", CrisisHours.display($0)) }
    }

    /// Whether the line answers in a language the reader reads. Then its name says what it is.
    func speaks(_ locale: Locale) -> Bool {
        languages.contains { Locale(identifier: $0).language.languageCode == locale.language.languageCode }
    }

    /// Small print: the kind of line when its name is in another language, when it is open, and whether it is free.
    func details(for locale: Locale = .appLanguage) -> [String] {
        [speaks(locale) ? nil : typeTitle, openingHours, isFree == true ? localized("crisis.free") : nil].compactMap(\.self)
    }

    /// The languages it answers in, unless the reader's is the only one.
    func languagesTitle(for locale: Locale = .appLanguage) -> String? {
        let names = languages.map { locale.localizedString(forIdentifier: $0) ?? $0 }
        return names.isEmpty || (names.count == 1 && speaks(locale)) ? nil : localized("crisis.languages", names.asList)
    }

    /// The name, marked with its own language so that VoiceOver pronounces it right.
    var spokenName: AttributedString {
        var text = AttributedString(name.isolated)
        if !speaks(.appLanguage), let language = languages.first { text.languageIdentifier = language }
        return text
    }
}

extension [String] {
    /// "English, Spanish", the way the app's language writes a list.
    var asList: String { formatted(.list(type: .and, width: .narrow).locale(.appLanguage)) }
}

/// The two searches in Maps.
enum MapSearch: String, CaseIterable {
    case urgentCare = "UrgentCare", emergencyDepartment = "EmergencyDepartment"

    var title: String { localized("crisis.find\(rawValue)") }

    /// Opens Maps, or the browser if someone removed Maps. No location is asked for or sent by this app.
    var url: URL { url(language: Locale.appLanguage.identifier) }

    func url(language: String) -> URL {
        let words = Self.findsPlaces[self]!.contains(language) ? localized("crisis.map\(rawValue)") : worksAnywhere(language)
        return URL(string: "https://maps.apple.com/")!.appending(queryItems: [URLQueryItem(name: "q", value: words)])
    }

    /// The languages whose own words find places in Apple Maps, tried in their cities in December 2026. "болница"
    /// found one hospital in Sofia, and "hospital" found 25, listed by their Bulgarian names.
    private static let findsPlaces: [Self: Set<String>] = [
        .urgentCare: ["en", "af", "es", "fil", "fr", "it", "nb", "nl", "pt-BR", "pt-PT", "zh-Hant"],
        .emergencyDepartment: ["en", "af", "de", "es", "fr", "it", "nl", "pt-BR", "pt-PT", "sv"],
    ]

    private func worksAnywhere(_ language: String) -> String {
        // "urgent care" finds little or nothing in Helsinki, Reykjavik, Seoul, Ulaanbaatar, Kyiv or Beijing.
        self == .urgentCare && !["fi", "is", "ko", "mn", "uk", "zh-Hans"].contains(language) ? "urgent care" : "hospital"
    }
}
