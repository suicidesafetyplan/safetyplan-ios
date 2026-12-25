import Foundation
import Testing
@testable import SafetyPlan

nonisolated struct CrisisCases: Decodable, Sendable {
    struct Resolve: Decodable, Sendable, CustomTestStringConvertible {
        struct Expect: Decodable, Equatable, Sendable {
            var entry, country, main, text: String?
            var emergency, others: [String]
            var findAHelpline: Bool
        }
        var note: String
        var chosen: String?
        var regions, languages: [String]
        var expect: Expect
        var testDescription: String { note }
    }
    struct Zone: Decodable, Sendable, CustomTestStringConvertible {
        var note, zone: String
        var current: String?
        var asked: [String]
        var expect: String?
        var testDescription: String { "\(note) \(zone)" }
    }
    struct Accept: Decodable, Sendable, CustomTestStringConvertible {
        var note, finalURL: String
        var status, bytes, countriesInDownload, countriesBuiltIn, revision, revisionInUse: Int
        var use: Bool
        var testDescription: String { note }
    }
    struct Validate: Sendable, CustomTestStringConvertible {
        var note: String
        var valid: Bool
        var file: Data
        var testDescription: String { note }
    }

    var resolve: [Resolve]
    var timeZones: [Zone]
    var accept: [Accept]

    static let shared = try! Fixtures.decode(CrisisCases.self, "crisis-cases.json")
    private static var json: [String: Any] { try! JSONSerialization.jsonObject(with: Fixtures.data("crisis-cases.json")) as! [String: Any] }
    static let fileData = try! JSONSerialization.data(withJSONObject: json["file"]!)
    static let file = try! CrisisFile(data: fileData)
    static let validate = (json["validate"] as! [[String: Any]]).map {
        Validate(note: $0["note"] as! String, valid: $0["valid"] as! Bool, file: try! JSONSerialization.data(withJSONObject: $0["file"]!))
    }

    /// A small file with made-up countries, for counting.
    static func data(countries: Int, revision: Int, bytes: Int = 0) -> Data {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let entries = (0..<countries).map { index in
            let id = String([letters[index / 26], letters[index % 26]])
            return ["id": id, "region": id, "emergency": [["display": "1", "dial": "1", "service": "all"]], "lines": []] as [String: Any]
        }
        var data = try! JSONSerialization.data(withJSONObject: ["schema": 1, "revision": revision, "countries": entries])
        if data.count < bytes { data.append(Data(repeating: 32, count: bytes - data.count)) }
        return data
    }
}

struct CrisisTests {
    let sandbox: Sandbox
    init() throws { sandbox = try Sandbox() }

    // MARK: Which numbers

    /// The iPhone has one signal, its region. The first real country in the list stands for it.
    @Test(arguments: CrisisCases.shared.resolve) func resolves(_ test: CrisisCases.Resolve) {
        let region = test.regions.first { CrisisResolver.countryCode($0) != nil }
        let help = CrisisResolver.resolve(chosen: test.chosen, region: region, languages: test.languages, in: CrisisCases.file)
        func name(_ line: CrisisLine) -> String {
            line.isDialedByHand ? "hand:\(line.display)" : "\(line.kind.rawValue):\(line.dial ?? line.url!.absoluteString)"
        }
        #expect(CrisisCases.Resolve.Expect(entry: help.entry, country: help.country, main: help.main.map(name), text: help.text.map(name),
                                           emergency: help.emergency.map(\.dial), others: help.others.map(name),
                                           findAHelpline: help.showsFindAHelpline) == test.expect)
    }

    @Test(arguments: ["419", "001", "ZZ", "", "XX", "150"]) func notACountry(_ region: String) {
        #expect(CrisisResolver.resolve(chosen: nil, region: region, languages: ["en"], in: CrisisCases.file) == CrisisHelp())
    }

    /// Every country in the world, with the file that ships: its own numbers or none.
    @Test func neverAnotherCountrysNumber() {
        let file = CrisisLibrary.loadBuiltIn()
        for country in CrisisResolver.countries {
            let help = CrisisResolver.resolve(chosen: nil, region: country, languages: ["en-US"], in: file)
            #expect(help.country == country)
            if let entry = help.entry.flatMap(file.entry) {
                #expect(entry.region == country)
                #expect(help.emergency == entry.emergency)
            } else {
                #expect(file.entries(in: country).isEmpty && help == CrisisHelp(country: country))
            }
        }
        #expect(CrisisResolver.countries.count > 240 && CrisisResolver.countries.isSuperset(of: ["US", "GB", "XK", "PS", "TW", "TK", "KP"]))
    }

    @Test func audienceLabels() throws {
        let kenya = try #require(CrisisCases.file.entry(id: "KE")), norway = try #require(CrisisCases.file.entry(id: "NO"))
        #expect(kenya.lines[0].audience == .youth)
        #expect(norway.lines.map(\.audience) == [.unknown, .everyone] && norway.lines[1].type == nil && norway.emergency[0].service == nil)
    }

    @Test func actions() throws {
        func actions(_ id: String) throws -> [String?] { try #require(CrisisCases.file.entry(id: id)).lines.map { $0.action?.absoluteString } }
        #expect(try actions("US") == ["tel:988", "sms:988", "sms:741741?&body=HOME"])
        #expect(try actions("ES") == ["tel:024", "https://wa.me/34900000000"])
        #expect(try actions("IS") == ["https://example.org/chat", "sms:1717"])
        #expect(try actions("CL") == [nil, "tel:6003607777"])
        #expect(CrisisCases.file.entry(id: "GB")?.emergency.first?.callURL?.absoluteString == "tel:999")
    }

    // MARK: The file

    @Test(arguments: CrisisCases.validate) func validates(_ test: CrisisCases.Validate) {
        #expect(((try? CrisisFile(data: test.file)) != nil) == test.valid)
    }

    /// The file that ships loads whole: no country, number or line skipped, and no value this version doesn't know.
    @Test func builtInFileLoadsWhole() throws {
        let url = try #require(Bundle.main.url(forResource: "lines", withExtension: "json"))
        let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let countries = try #require(json["countries"] as? [[String: Any]])
        let file = try CrisisFile(data: Data(contentsOf: url))
        #expect(CrisisLibrary.loadBuiltIn() == file)
        #expect(file.revision == json["revision"] as? Int && file.revision >= 1 && json["temporary"] == nil)
        #expect(file.countries.count == countries.count && countries.count >= 240)
        for (entry, raw) in zip(file.countries, countries) {
            let lines = try #require(raw["lines"] as? [[String: Any]])
            #expect(entry.id == raw["id"] as? String)
            #expect(entry.emergency.map(\.dial) == (raw["emergency"] as? [[String: Any]])?.map { $0["dial"] as? String })
            #expect(entry.lines.map(\.display) == lines.map { $0["display"] as? String ?? ($0["url"] as? String).flatMap(URL.init)?.host() }, "\(entry.id)")
            #expect(entry.lines.map(\.dial) == lines.map { $0["dial"] as? String }, "\(entry.id)")
            #expect(entry.emergency.allSatisfy { $0.service != nil && $0.callURL != nil })
            // Every button opens something.
            #expect(entry.lines.allSatisfy { $0.type != nil && $0.audience != .unknown && $0.isDialedByHand == ($0.action == nil) }, "\(entry.id)")
            #expect(CrisisResolver.countryCode(entry.region) != nil, "\(entry.id)")
        }
    }

    // MARK: Updates

    private func library(countries: Int, revision: Int) throws -> CrisisLibrary {
        CrisisLibrary(folder: sandbox.url.appending(path: "Crisis"),
                      builtIn: try CrisisFile(data: CrisisCases.data(countries: countries, revision: revision)))
    }

    @Test(arguments: CrisisCases.shared.accept) func acceptsOnlyGoodDownloads(_ test: CrisisCases.Accept) throws {
        let library = try library(countries: test.countriesBuiltIn, revision: test.revisionInUse)
        let data = test.bytes == 0 ? Data() : CrisisCases.data(countries: test.countriesInDownload, revision: test.revision, bytes: test.bytes)
        let download = CrisisDownload(status: test.status, finalURL: URL(string: test.finalURL), data: data)
        #expect((library.accept(download, inUse: library.current()) != nil) == test.use)
        #expect(library.current().revision == (test.use ? test.revision : test.revisionInUse))
    }

    private func download(_ data: Data) -> CrisisDownload { CrisisDownload(status: 200, finalURL: CrisisDownload.address, data: data) }

    @Test func keepsTheLastGoodCopy() throws {
        let library = try library(countries: 10, revision: 1)
        let good = CrisisCases.data(countries: 11, revision: 2)
        #expect(library.accept(download(good), inUse: library.current())?.revision == 2)
        for bad in [Data(), Data("<html>".utf8), good.prefix(good.count / 2), CrisisCases.data(countries: 3, revision: 9)] {
            #expect(library.accept(download(bad), inUse: library.current()) == nil)
        }
        #expect(library.current().revision == 2 && library.current().countries.count == 11)
    }

    @Test func damagedCopyFallsBackToTheBuiltIn() throws {
        let library = try library(countries: 10, revision: 1)
        #expect(library.accept(download(CrisisCases.data(countries: 10, revision: 2)), inUse: library.current()) != nil)
        try Data("{}".utf8).write(to: library.folder.appending(path: "lines.json"))
        #expect(library.current().revision == 1)
    }

    @Test func afterAnAppUpdateTheHigherRevisionWins() throws {
        #expect(try library(countries: 10, revision: 1).accept(download(CrisisCases.data(countries: 10, revision: 5)), inUse: .empty) != nil)
        #expect(try library(countries: 10, revision: 4).current().revision == 5)
        #expect(try library(countries: 10, revision: 5).current().revision == 5)
        #expect(try library(countries: 10, revision: 6).current().revision == 6)
    }

    /// Nothing in the request says who or where someone is.
    @Test func requestSaysNothingAboutThePerson() {
        let configuration = CrisisDownload.configuration
        #expect(CrisisDownload.address.absoluteString == "https://suicidesafetyplan.app/crisis/v1/lines.json")
        #expect(configuration.httpAdditionalHeaders as? [String: String] == ["Accept": "application/json", "Accept-Language": "*", "User-Agent": "SafetyPlan"])
        #expect(!configuration.httpShouldSetCookies && configuration.httpCookieAcceptPolicy == .never && configuration.urlCredentialStorage != URLCredentialStorage.shared)
    }

    private final class Web {
        var date = Date(timeIntervalSince1970: 1_800_000_000)
        var region: String? = "GB"
        var zone = "Europe/London"
        let calls = Calls()
    }

    private nonisolated final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var _count = 0
        var count: Int { lock.withLock { _count } }
        func add() { lock.withLock { _count += 1 } }
    }

    private func model(_ web: Web, builtIn: CrisisFile = CrisisCases.file, returns data: Data? = nil) -> CrisisModel {
        let calls = web.calls
        return CrisisModel(settings: AppSettings(defaults: sandbox.defaults),
                           library: CrisisLibrary(folder: sandbox.url.appending(path: "Crisis"), builtIn: builtIn), languages: ["en"],
                           phone: { (web.region, web.zone) }, now: { web.date }) {
            calls.add()
            guard let data else { throw URLError(.notConnectedToInternet) }
            return CrisisDownload(status: 200, finalURL: CrisisDownload.address, data: data)
        }
    }

    @Test func checksOnceADay() async {
        let web = Web()
        await model(web).checkForUpdate()
        await model(web).checkForUpdate()
        #expect(web.calls.count == 1, "Also after a failure, and across launches")
        web.date += 86_399
        await model(web).checkForUpdate()
        #expect(web.calls.count == 1)
        web.date += 1
        await model(web).checkForUpdate()
        #expect(web.calls.count == 2)
        web.date -= 10 * 86_400
        await model(web).checkForUpdate()
        #expect(web.calls.count == 3, "A clock that was wrong can't stop updates")
    }

    @Test func showsANewFileAtOnce() async throws {
        var json = try #require(JSONSerialization.jsonObject(with: CrisisCases.fileData) as? [String: Any])
        json["revision"] = 6
        let model = model(Web(), returns: try JSONSerialization.data(withJSONObject: json))
        #expect(model.file.revision == 5)
        await model.checkForUpdate()
        #expect(model.file.revision == 6 && model.help.main?.dial == "116123")
    }

    // MARK: Country

    @Test(arguments: CrisisCases.shared.timeZones) func suggestsACountry(_ test: CrisisCases.Zone) {
        #expect(TimeZoneCountries().suggestion(zone: test.zone, current: test.current, asked: Set(test.asked), in: CrisisCases.file) == test.expect)
    }

    /// Nearly every zone this phone knows has a country, so nobody abroad is missed.
    @Test func knowsTheSystemsTimeZones() throws {
        let zones = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: #require(Bundle.main.url(forResource: "time-zones", withExtension: "json"))))
        let missing = TimeZone.knownTimeZoneIdentifiers.filter { zones[$0] == nil && !$0.hasPrefix("Antarctica/") && !["GMT", "UTC"].contains($0) }
        #expect(missing == [])
        #expect(zones.values.joined().allSatisfy { CrisisResolver.countryCode($0) != nil })
    }

    @Test func asksOncePerCountry() {
        let web = Web()
        web.zone = "Europe/Madrid"
        #expect(model(web).suggestedCountry == "ES")
        model(web).answerSuggestion("ES", switchTo: false)
        #expect(model(web).suggestedCountry == nil && model(web).help.country == "GB")

        web.zone = "Europe/Berlin"
        let crisis = model(web)
        crisis.answerSuggestion("DE", switchTo: true)
        #expect(model(web).help.country == "DE" && model(web).suggestedCountry == nil)

        // Home again.
        web.zone = "Europe/London"
        crisis.refresh()
        #expect(crisis.suggestedCountry == "GB")
    }

    @Test func choosingACountry() {
        let web = Web()
        web.zone = "Europe/Madrid"
        let crisis = model(web)
        crisis.choose("BE-nl")
        #expect(crisis.help.entry == "BE-nl" && crisis.suggestedCountry == nil, "Just picked: don't ask")
        #expect(model(web).help.entry == "BE-nl")
        crisis.choose("TH")
        #expect(crisis.help == CrisisHelp(country: "TH"))
        crisis.choose(nil)
        #expect(crisis.help.country == "GB")
    }

    @Test func countryList() throws {
        let english = Locale(identifier: "en")
        let choices = model(Web()).countryChoices(locale: english)
        #expect(Set(choices.map(\.id)).count == choices.count && choices.count > 240)
        #expect(choices.first { $0.id == "ES" }?.name == "Spain" && choices.first { $0.id == "TH" }?.name == "Thailand")
        #expect(choices.contains { $0.id == "BE-nl" } && choices.contains { $0.id == "BE-fr" } && !choices.contains { $0.id == "BE" })
        #expect(choices.first { $0.id == "BE-nl" }?.name.contains("Belgium") == true)
        #expect(choices.map(\.name) == choices.map(\.name).sorted { $0.compare($1, options: [.caseInsensitive, .diacriticInsensitive], locale: english) == .orderedAscending })
        #expect(choices.allSatisfy { $0.name != $0.id })
    }

    // MARK: Hours

    @Test func hoursInOtherLanguages() {
        let text = "Mon–Fri 08:00–20:00, Sat 08:00–16:00", german = Locale(identifier: "de")
        #expect(CrisisHours.display(text, locale: Locale(identifier: "en")) == text)
        #expect(CrisisHours.display(text, locale: german) == "Mo–Fr 08:00–20:00, Sa 08:00–16:00")
        #expect(CrisisHours.display("Mon, Wed 16:00–20:00; Tue, Thu 09:00–13:00", locale: german) == "Mo, Mi 16:00–20:00; Di, Do 09:00–13:00")
        #expect(CrisisHours.display("09:00–24:00", locale: german) == "09:00–24:00")
    }

    @Test func hoursReadCorrectlyRightToLeft() {
        let arabic = CrisisHours.display("Sun–Thu 09:00–24:00", locale: Locale(identifier: "ar"))
        #expect(arabic.contains("\u{2066}09:00–24:00\u{2069}"))
        #expect(!arabic.contains("Sun") && arabic.hasPrefix("\u{2068}أحد\u{2069}–"), "\(arabic)")
    }

    @Test(arguments: ["Weekdays 9 to 5", "Monday 09:00–10:00", "Mon-Fri 08:00-20:00", "24/7", "", "Mon–Fri", "09:00–24:00 local time"])
    func otherHoursAreLeftAlone(_ text: String) {
        #expect(CrisisHours.display(text, locale: Locale(identifier: "de")) == (text == "Mon–Fri" ? "Mo–Fr" : text))
    }
}
