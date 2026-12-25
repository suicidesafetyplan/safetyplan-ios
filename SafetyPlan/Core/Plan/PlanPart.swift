import Foundation

/// The seven sections as the person sees them, in their fixed order: six lists, then Other, which is one text.
nonisolated enum PlanPart: Hashable, Identifiable, Sendable, CaseIterable {
    case section(PlanSection)
    case other

    static let allCases = PlanSection.allCases.map(PlanPart.section) + [.other]

    /// The name used in text keys, icons and the Guide.
    var name: String {
        switch self {
        case .section(let section): section.rawValue
        case .other: "other"
        }
    }

    var id: String { name }
    var title: String { localized("section.\(name).title") }
    var question: String { localized("section.\(name).question") }
    var icon: String { "section-\(name)" }
    var draftKey: DraftStore.Key {
        switch self {
        case .section(let section): .section(section)
        case .other: .other
        }
    }

    /// Things others might write. None for Contacts and Other.
    var examples: [String] {
        switch self {
        case .section(.contacts), .other: []
        case .section(let section): (1...4).map { localized("example.\(section.rawValue).\($0)") }
        }
    }
}
