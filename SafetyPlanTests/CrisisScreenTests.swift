import Foundation
import Testing
import UIKit
@testable import SafetyPlan

/// What Crisis shows, checked on the hotline file the app ships. No link is ever opened.
struct CrisisScreenTests {
    static let file = CrisisLibrary(folder: URL.temporaryDirectory.appending(path: "none-\(UUID().uuidString)")).current()
    static let phone = PhoneAbility(canCall: true, canText: true)
    static let iPad = PhoneAbility(canCall: false, canText: true, canTextHelplines: false)

    private func help(_ country: String?, languages: [String] = ["en"]) -> CrisisHelp {
        CrisisResolver.resolve(chosen: country, region: nil, languages: languages, in: Self.file)
    }

    private func emergency(_ country: String) -> [String] {
        EmergencyChoice.all(help(country).emergency).map { "\($0.number.callURL?.absoluteString ?? "") \($0.title)" }
    }

    @Test func largeButtonNamesTheServiceItReaches() {
        #expect(emergency("US") == ["tel:911 Emergency services"])
        #expect(emergency("TR") == ["tel:112 Emergency services"])
        #expect(emergency("CL") == ["tel:131 Ambulance", "tel:133 Police", "tel:132 Fire department"])
        #expect(emergency("LA") == ["tel:1195 Ambulance", "tel:1191 Police", "tel:1190 Fire department"])
        #expect(emergency("BE-nl") == ["tel:112 Emergency services", "tel:101 Police"])
        #expect(emergency("KP") == [])
        // One number for two services is one button.
        #expect(emergency("JP") == ["tel:119 Ambulance, Fire department", "tel:110 Police"])
    }

    @Test func theSpecialCountries() throws {
        let us = help("US")
        #expect(us.main?.actionTitle == "Call 988" && us.main?.action?.absoluteString == "tel:988")
        #expect(us.text?.actionTitle.withoutMarks == "Text HOME to 741741" && us.text?.action?.absoluteString == "sms:741741?&body=HOME")
        #expect(us.others.map(\.audienceTitle) == [nil, "For veterans", "For people who are deaf or hard of hearing"])
        #expect(us.others.last?.actionTitle == "Open 988lifeline.org")

        #expect(help("BE", languages: ["nl-BE"]).main?.name == "Zelfmoordlijn 1813")
        #expect(help("BE", languages: ["en"]).main?.name == "Centre de Prévention du Suicide")

        for country in ["TR", "KP", "LA"] { #expect(help(country).main == nil && help(country).showsFindAHelpline) }
        #expect(help("LA").others.map(\.audienceTitle) == ["For young people"])

        let star = try #require(help("CL").others.first)
        #expect(star.display == "*4141" && star.isDialedByHand && star.action == nil && !star.canOpen(with: Self.phone))
        #expect(help(nil).country == nil && help(nil).emergency.isEmpty && help(nil).showsFindAHelpline)
    }

    @Test func waysToReachOneServiceShareACard() {
        func cards(_ country: String) -> [[String]] {
            let cards = help(country).cards
            return [cards.main, cards.text, cards.more].map { $0.map(\.actionTitle.withoutMarks) }
        }
        #expect(cards("US") == [["Call 988", "Text 988"], ["Text HOME to 741741"], ["Text 838255", "Open 988lifeline.org"]])
        #expect(cards("GU").first == ["Call 988", "Text 988"])
        // Austria's chat has hours of its own, so it isn't under "Open 24 hours".
        #expect(help("AT").cards.main.count == 1 && help("AT").cards.more.contains { $0.name == help("AT").main?.name && $0.hours != nil })
        // Uruguay's *0767 has to be dialed by hand.
        #expect(help("UY").cards.main.count == 1 && help("UY").cards.more.contains(where: \.isDialedByHand))
    }

    @Test func cardsHoldEveryLineOnce() {
        for country in Self.file.countries {
            let cards = help(country.id).cards, all = cards.main + cards.text + cards.more
            #expect(all.count == country.lines.count && Set(all) == Set(country.lines), "\(country.id)")
            #expect(cards.main.first == help(country.id).main, "\(country.id)")
        }
    }

    /// Every number and link in the file, on a phone and on an iPad.
    @Test func everyLineHasAnActionOrANumberToCopy() {
        for country in Self.file.countries {
            for number in country.emergency { #expect(number.callURL?.absoluteString == "tel:" + number.dial, "\(country.id)") }
            for line in country.lines {
                #expect(!line.actionTitle.contains("%") && !line.actionTitle.hasPrefix("crisis."), "\(country.id) \(line.name)")
                #expect(line.canOpen(with: Self.phone) != line.isDialedByHand, "\(country.id) \(line.name)")
                if !line.isDialedByHand { #expect(line.action != nil, "\(country.id) \(line.name)") }
                if line.kind == .call || line.kind == .text { #expect(!line.canOpen(with: Self.iPad) && !line.display.isEmpty) }
                if line.audience != .everyone { #expect(line.audienceTitle != nil, "\(country.id) \(line.name)") }
                for detail in line.details() + [line.languagesTitle()].compactMap(\.self) { #expect(!detail.contains("%") && !detail.hasPrefix("crisis."), "\(country.id) \(detail)") }
            }
        }
    }

    @Test func smallPrintIsInTheReadersLanguage() throws {
        let dutch = try #require(help("BE-nl").others.last), us = try #require(help("US").main)
        let english = Locale(identifier: "en"), reader = Locale(identifier: "nl")
        #expect(dutch.details(for: english) == ["Emotional support line", "Hours: Mon–Sat 16:00–22:00, Wed 14:00–22:00", "Free"])
        #expect(dutch.languagesTitle(for: english) == "Languages: Dutch")
        // Its own readers know from the name what it is, and that it answers in their language.
        #expect(dutch.details(for: reader).count == 2 && dutch.languagesTitle(for: reader) == nil)
        #expect(us.details(for: english) == ["Open 24 hours", "Free"] && us.languagesTitle(for: english) == "Languages: English, Spanish")
    }

    @Test func headingsKeepTheirWordsWhole() {
        let long = "Waarschuwingssignalen", fitted = Heading.fit(long, size: 56, weight: .semibold, width: 330)
        #expect(fitted < 56 && fitted >= 28)
        #expect((long as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: fitted, weight: .semibold)]).width <= 330)
        #expect(Heading.fit("Reasons to Live", size: 56, weight: .semibold, width: 330) == 56)
        // These break between letters, so a long line is no reason to shrink.
        #expect(Heading.fit("สถานที่ช่วยเบนความคิด", size: 56, weight: .semibold, width: 330) == 56)
    }

    @Test func mapSearches() {
        #expect(MapSearch.allCases.map(\.url.absoluteString) == ["https://maps.apple.com/?q=urgent%20care", "https://maps.apple.com/?q=emergency%20department"])
        // Words that find nothing in Apple Maps are left out.
        #expect(MapSearch.allCases.map { $0.url(language: "bg").query() } == ["q=urgent%20care", "q=hospital"])
        #expect(MapSearch.allCases.map { $0.url(language: "ko").query() } == ["q=hospital", "q=hospital"])
    }

    @Test func feedbackHoldsVersionDeviceAndCountryOnly() throws {
        let url = Feedback.url(country: "BE-nl", version: "2.0.0 (10)", device: "iPhone18,3, iOS 26.2")
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(url.absoluteString.hasPrefix("mailto:support@inquiryhealth.com?subject=Safety%20Plan%20app&body="))
        let body = try #require(parts.queryItems?.last?.value)
        #expect(body.contains("App version: 2.0.0 (10)\nPhone: iPhone18,3, iOS 26.2\nCountry in the app: Belgium (Dutch) [BE-nl]"))
        #expect(Feedback.url(country: nil).absoluteString.contains("mailto:"))
        #expect(!AppInfo.shortVersion.isEmpty && AppInfo.device.contains("iOS"))
    }

    // MARK: The country list

    private func search(_ locale: String = "en") -> CountrySearch {
        let locale = Locale(identifier: locale)
        let names = ["CI", "ES", "US", "GB", "AE", "RE", "TR", "AX", "KP", "KR", "BE-nl"].map { CountryChoice(id: $0, name: CrisisModel.name(of: $0, locale: locale)) }
        return CountrySearch(choices: names, locale: locale)
    }

    @Test(arguments: [("cote d'iv", "en", "CI"), ("REUNION", "en", "RE"), ("aland", "en", "AX"), ("espana", "es", "ES"), ("turkiye", "tr", "TR"),
                      ("gb", "en", "GB"), ("  south  korea", "en", "KR"), ("ايطاليا", "ar", nil), ("إسبانيا", "ar", "ES"), ("dutch", "en", "BE-nl")])
    func findsACountry(_ query: String, _ locale: String, _ expected: String?) {
        #expect(search(locale).matches(query).first?.id == expected, "\(search(locale).matches(query))")
    }

    @Test func searchPutsBeginningsFirst() {
        #expect(search().matches("united").map(\.id).sorted() == ["AE", "GB", "US"])
        #expect(search().matches("korea").count == 2 && search().matches("xyz").isEmpty && search().matches(" ").count == 11)
    }

    @Test func asksAboutEachCountryOnce() throws {
        let sandbox = try Sandbox()
        let settings = AppSettings(defaults: sandbox.defaults)
        func model() -> CrisisModel {
            CrisisModel(settings: settings, library: CrisisLibrary(folder: sandbox.url), phone: { ("US", "Europe/Madrid") })
        }
        #expect(model().suggestedCountry == "ES")
        model().answerSuggestion("ES", switchTo: false)
        #expect(model().suggestedCountry == nil && model().help.country == "US")
    }
}

private extension String {
    var withoutMarks: String { filter { !"\u{2066}\u{2068}\u{2069}".contains($0) } }
}
