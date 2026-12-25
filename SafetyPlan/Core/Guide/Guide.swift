import Foundation

/// The Guide's pages, from `guide.json` in the app's language.
nonisolated struct Guide: Decodable, Equatable, Sendable {
    var articles: [GuideArticle]

    static let current: Guide = {
        guard let url = Bundle.main.url(forResource: "guide", withExtension: "json"), let data = try? Data(contentsOf: url),
              let guide = try? JSONDecoder().decode(Guide.self, from: data) else { return Guide(articles: []) }
        return guide
    }()
}

nonisolated struct GuideArticle: Decodable, Hashable, Identifiable, Sendable {
    var id: String
    /// In the list and in the bar.
    var title: String
    /// Above the text.
    var headline: String
    var blocks: [GuideBlock]

    private enum Key: String, CodingKey { case id, title, headline, blocks }

    init(from decoder: any Decoder) throws {
        let article = try decoder.container(keyedBy: Key.self)
        id = try article.decode(String.self, forKey: .id)
        title = try article.decode(String.self, forKey: .title)
        headline = try article.decode(String.self, forKey: .headline)
        blocks = try article.decode([Known].self, forKey: .blocks).compactMap(\.block)
    }

    /// Leaves out a block of a type this version doesn't know.
    private struct Known: Decodable {
        var block: GuideBlock?
        init(from decoder: any Decoder) throws { block = try GuideBlock(from: decoder) }
    }
}

nonisolated enum GuideBlock: Hashable, Sendable {
    case paragraph(String), heading(String), note(String)
    case bullets([String]), numbered([String])
    case link(String, URL)
    /// The person's own entries.
    case planSection(PlanSection)
    case openCrisis

    private enum Key: String, CodingKey { case type, text, items, url, section }

    /// Nil for an unknown type.
    init?(from decoder: any Decoder) throws {
        let block = try decoder.container(keyedBy: Key.self)
        func text() throws -> String { try block.decode(String.self, forKey: .text) }
        switch try block.decode(String.self, forKey: .type) {
        case "paragraph": self = .paragraph(try text())
        case "heading": self = .heading(try text())
        case "note": self = .note(try text())
        case "bullets": self = .bullets(try block.decode([String].self, forKey: .items))
        case "numbered": self = .numbered(try block.decode([String].self, forKey: .items))
        case "link": self = .link(try text(), try block.decode(URL.self, forKey: .url))
        case "planSection": self = .planSection(try block.decode(PlanSection.self, forKey: .section))
        case "openCrisis": self = .openCrisis
        default: return nil
        }
    }
}
