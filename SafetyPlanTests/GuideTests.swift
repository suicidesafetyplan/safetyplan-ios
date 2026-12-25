import Foundation
import Testing
@testable import SafetyPlan

struct GuideTests {
    /// Every language's Guide opens, with all pages in order and nothing left out.
    @Test func everyLanguageHasEveryPage() throws {
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        #expect(languages.count > 50)
        for language in languages {
            let url = try #require(Bundle.main.url(forResource: "guide", withExtension: "json", subdirectory: nil, localization: language), "\(language)")
            let data = try Data(contentsOf: url)
            let guide = try JSONDecoder().decode(Guide.self, from: data)
            #expect(guide.articles.map(\.id) == ["overview", "coping", "recovering", "safetyPlan", "suicidePrevention", "environment", "resources"], "\(language)")
            let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: [[String: Any]]])
            #expect(guide.articles.map(\.blocks.count) == json["articles"]?.map { ($0["blocks"] as? [Any])?.count ?? 0 }, "\(language)")
        }
    }

    @Test func leavesOutWhatItDoesNotKnow() throws {
        let json = #"{"articles":[{"id":"a","title":"T","headline":"H","new":1,"blocks":[{"type":"video","file":"x"},{"type":"paragraph","text":"P"},{"type":"link","text":"L","url":"https://example.org/"},{"type":"planSection","section":"coping"}]}]}"#
        let guide = try JSONDecoder().decode(Guide.self, from: Data(json.utf8))
        #expect(guide.articles[0].blocks == [.paragraph("P"), .link("L", URL(string: "https://example.org/")!), .planSection(.coping)])
    }

    @Test func pagesLinkOnlyToWebsites() {
        for case .link(_, let url) in Guide.current.articles.flatMap(\.blocks) { #expect(url.scheme == "https") }
        #expect(InstructionsView.privacyPolicy.absoluteString == "https://suicidesafetyplan.app/privacy.html")
    }
}
