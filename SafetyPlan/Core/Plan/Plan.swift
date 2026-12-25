import Foundation

/// The sections of a plan that hold a list, in the order they are shown. "Other" comes after them and is
/// one free text (`Plan.other`). The raw value is the name in the plan file, in text keys
/// (`section.<raw>.title`) and in the Guide.
nonisolated enum PlanSection: String, CaseIterable, Codable, Sendable, Identifiable {
    case warningSigns, coping, reasonsToLive, contacts, places, environment

    var id: String { rawValue }
}

/// One entry. Only contacts have a phone.
nonisolated struct PlanItem: Identifiable, Hashable, Codable, Sendable {
    /// An uppercase UUID.
    var id: String
    var section: PlanSection
    /// The entry, or a contact's name. Empty for a contact with only a number.
    var text: String
    /// As the person wrote it. Dial with `PhoneNumber`.
    var phone: String?

    init(id: String = UUID().uuidString, section: PlanSection, text: String, phone: String? = nil) {
        self.id = id
        self.section = section
        self.text = text
        self.phone = phone
    }

    /// Nothing written: such an entry is never saved.
    var isBlank: Bool { PlanText.isBlank(text) && PlanText.isBlank(phone ?? "") }

    /// A contact's name, or the number when there is no name.
    var displayName: String { PlanText.isBlank(text) ? phone ?? "" : text }
}

nonisolated struct Plan: Hashable, Sendable {
    /// All sections together. Inside a section, the order here is the order shown.
    var items: [PlanItem] = []
    var other = ""
    /// When it was last saved. Nil in a file that doesn't say.
    var updated: Date?

    func items(in section: PlanSection) -> [PlanItem] { items.filter { $0.section == section } }

    var isEmpty: Bool { items.isEmpty && PlanText.isBlank(other) }

    /// The same words, whatever the date.
    func hasSameContent(as plan: Plan) -> Bool { items == plan.items && other == plan.other }
}

nonisolated enum PlanText {
    static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }

    static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// For comparing two entries: trimmed, and one spelling for each accented letter.
    static func key(_ text: String) -> String { trimmed(text).precomposedStringWithCanonicalMapping }
}
