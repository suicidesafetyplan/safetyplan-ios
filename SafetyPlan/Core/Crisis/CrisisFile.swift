import Foundation

/// The hotline file, `lines.json`. Decoding is the check: a file with a country or number that isn't well formed
/// throws and is not used at all. Fields and values added later are not errors, because old versions of the app
/// stay in use for years. The rules are tested against `shared/fixtures/crisis-cases.json`.
nonisolated struct CrisisFile: Decodable, Equatable, Sendable {
    var revision: Int
    var countries: [CrisisCountry]

    static let empty = CrisisFile(revision: -1, countries: [])

    init(revision: Int, countries: [CrisisCountry]) {
        (self.revision, self.countries) = (revision, countries)
    }

    init(data: Data) throws { self = try JSONDecoder().decode(CrisisFile.self, from: data) }

    private enum Key: String, CodingKey { case schema, revision, countries }

    init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: Key.self)
        try file.require(file.decode(Int.self, forKey: .schema) == 1, .schema)
        revision = try file.decode(Int.self, forKey: .revision)
        countries = try file.decode([CrisisCountry].self, forKey: .countries)
        try file.require(!countries.isEmpty && Set(countries.map(\.id)).count == countries.count, .countries)
    }

    func entry(id: String) -> CrisisCountry? { countries.first { $0.id.caseInsensitiveCompare(id) == .orderedSame } }

    func entries(in region: String) -> [CrisisCountry] { countries.filter { $0.region == region } }
}

/// One country, or one of a country's languages (Belgium).
nonisolated struct CrisisCountry: Decodable, Equatable, Identifiable, Sendable {
    /// "GB", or "BE-nl".
    var id: String
    var region: String
    var language: String?
    /// The first is for the main button. Empty in the few places that have no emergency number.
    var emergency: [EmergencyNumber]
    var lines: [CrisisLine]

    private enum Key: String, CodingKey { case id, region, language, emergency, lines }

    init(from decoder: any Decoder) throws {
        let country = try decoder.container(keyedBy: Key.self)
        id = try country.decode(String.self, forKey: .id)
        region = try country.decode(String.self, forKey: .region)
        language = try country.decodeIfPresent(String.self, forKey: .language)
        try country.require(region.wholeMatch(of: /[A-Z]{2}/) != nil, .region)
        try country.require(id == region + (language.map { "-" + $0 } ?? ""), .id)
        emergency = try country.decode([EmergencyNumber].self, forKey: .emergency)
        lines = try country.decode([KnownLine].self, forKey: .lines).compactMap(\.line)
    }

    /// Skips a line of a kind this version doesn't know.
    private struct KnownLine: Decodable {
        var line: CrisisLine?
        private enum Key: String, CodingKey { case kind }

        init(from decoder: any Decoder) throws {
            let kind = try decoder.container(keyedBy: Key.self).decode(String.self, forKey: .kind)
            line = CrisisLine.Kind(rawValue: kind) == nil ? nil : try CrisisLine(from: decoder)
        }
    }
}

nonisolated struct EmergencyNumber: Decodable, Hashable, Sendable {
    /// Text: `crisis.service…`.
    enum Service: String, Sendable { case all, police, ambulance, fire }

    var display: String
    var dial: String
    /// Nil for a service this version doesn't know: show no label.
    var service: Service?

    private enum Key: String, CodingKey { case display, dial, service }

    init(from decoder: any Decoder) throws {
        let number = try decoder.container(keyedBy: Key.self)
        display = try number.text(.display)
        dial = try number.dial(.dial)
        service = Service(rawValue: (try? number.decode(String.self, forKey: .service)) ?? "")
    }

    var callURL: URL? { PhoneNumber.callURL(dial: dial) }
}

nonisolated struct CrisisLine: Decodable, Hashable, Sendable {
    enum Kind: String, Sendable { case call, text, whatsapp, web }
    /// Text: `crisis.type…`.
    enum LineType: String, Sendable { case suicide, mentalHealth = "mental-health", general }
    /// Text: `crisis.audience…`.
    enum Audience: Hashable, Sendable {
        case everyone, youth, veterans, deaf, lgbtq
        /// Only for some people, but this version doesn't know whom. Show it without a label.
        case unknown

        init(_ name: String?) {
            self = switch name {
            case nil: .everyone
            case "youth": .youth
            case "veterans": .veterans
            case "deaf": .deaf
            case "lgbtq": .lgbtq
            default: .unknown
            }
        }
    }

    /// The service's own name. Never translated.
    var name: String
    var type: LineType?
    var kind: Kind
    /// The number as the service writes it, or a website's name.
    var display: String
    /// Nil for a web line, and for a number with * or #, which has to be dialed by hand.
    var dial: String?
    /// The word to send, for a text line that asks for one. Never translated.
    var keyword: String?
    var url: URL?
    /// Nil when it isn't known.
    var isFree: Bool?
    var isOpen24h: Bool?
    /// As written in the file. Show `CrisisHours.display`.
    var hours: String?
    var languages: [String]
    var audience: Audience

    private enum Key: String, CodingKey { case name, type, kind, display, dial, keyword, url, free, open24h, hours, languages, audience }

    init(from decoder: any Decoder) throws {
        let line = try decoder.container(keyedBy: Key.self)
        name = try line.text(.name)
        guard let kind = Kind(rawValue: try line.decode(String.self, forKey: .kind)) else { throw line.problem(.kind) }
        self.kind = kind
        type = LineType(rawValue: try line.decodeIfPresent(String.self, forKey: .type) ?? "")
        keyword = try line.decodeIfPresent(String.self, forKey: .keyword).flatMap { PlanText.isBlank($0) ? nil : $0 }
        isFree = try line.decodeIfPresent(Bool.self, forKey: .free)
        isOpen24h = try line.decodeIfPresent(Bool.self, forKey: .open24h)
        hours = try line.decodeIfPresent(String.self, forKey: .hours).flatMap { PlanText.isBlank($0) ? nil : $0 }
        languages = try line.decodeIfPresent([String].self, forKey: .languages) ?? []
        audience = Audience(try line.decodeIfPresent(String.self, forKey: .audience))

        if let link = try line.decodeIfPresent(String.self, forKey: .url) {
            guard let url = URL(string: link), url.scheme?.lowercased() == "https", url.host()?.isEmpty == false else { throw line.problem(.url) }
            self.url = url
        }
        // A web line has no number to show.
        if kind == .web, try !line.contains(.display) || line.decodeNil(forKey: .display) {
            display = url?.host() ?? name
        } else {
            display = try line.text(.display)
        }
        if try line.decodeIfPresent(String.self, forKey: .dial) != nil { dial = try line.dial(.dial) }
        switch kind {
        case .web: try line.require(url != nil, .url)
        case .call: try line.require(dial != nil || display.contains(/[*#]/), .dial)
        case .text, .whatsapp: try line.require(dial != nil, .dial)
        }
    }

    /// A number with * or #. iPhones don't dial these from an app: show it with Copy and no Call button.
    var isDialedByHand: Bool { kind == .call && dial == nil }

    /// What the line's button opens. Nil when it is dialed by hand.
    var action: URL? {
        switch kind {
        case .call: dial.flatMap(PhoneNumber.callURL(dial:))
        case .text: dial.flatMap { PhoneNumber.textURL(dial: $0, message: keyword) }
        case .whatsapp: url ?? dial.flatMap { PhoneNumber.whatsAppURL(dial: $0, message: keyword) }
        case .web: url
        }
    }
}

nonisolated private extension KeyedDecodingContainer {
    func problem(_ key: Key) -> DecodingError {
        .dataCorruptedError(forKey: key, in: self, debugDescription: "Not well formed")
    }

    func require(_ condition: Bool, _ key: Key) throws { if !condition { throw problem(key) } }

    func text(_ key: Key) throws -> String {
        let text = try decode(String.self, forKey: key)
        try require(!PlanText.isBlank(text), key)
        return text
    }

    /// Only 0–9, with an optional + in front.
    func dial(_ key: Key) throws -> String {
        let dial = try decode(String.self, forKey: key)
        try require(dial.wholeMatch(of: /\+?[0-9]+/) != nil, key)
        return dial
    }
}
