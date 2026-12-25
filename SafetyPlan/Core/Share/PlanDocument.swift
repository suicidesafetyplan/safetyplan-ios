import Foundation

/// The plan as something to read outside the app: the shared text and the PDF are both made from this.
struct PlanDocument: Equatable {
    struct Entry: Equatable, Sendable {
        var text: String
        /// Only a contact's.
        var phone: String?
    }

    struct Part: Equatable, Sendable {
        var title: String
        var entries: [Entry]
    }

    struct Number: Equatable, Sendable {
        /// Whose number it is, and "Emergency number: 911" on its own.
        var title: String
        /// The number, opening hours and so on, one under the other.
        var details: [String] = []
    }

    /// For the shared text and the preview: "Maya: 555-0112".
    static func line(_ entry: Entry, separator: String) -> String {
        guard let phone = entry.phone else { return entry.text }
        return entry.text + separator + (entry.text.hasRightToLeft ? phone.isolated : phone.asNumber)
    }

    /// All seven sections in their fixed order, empty ones included.
    var parts: [Part]
    var updated: Date?
    /// "Crisis numbers for Spain".
    var crisisTitle: String
    var numbers: [Number]

    init(plan: Plan, help: CrisisHelp) {
        parts = PlanPart.allCases.map { part in
            switch part {
            case .section(let section):
                Part(title: part.title, entries: plan.items(in: section).map { item in
                    PlanText.isBlank(item.text) ? Entry(text: (item.phone ?? "").asNumber) : Entry(text: item.text, phone: item.phone)
                })
            case .other:
                Part(title: part.title, entries: PlanText.isBlank(plan.other) ? [] : [Entry(text: PlanText.trimmed(plan.other))])
            }
        }
        updated = plan.updated
        crisisTitle = help.country.map { localized("pdf.crisisHeading", CrisisModel.name(of: help.entry ?? $0)) } ?? localized("crisis.title")
        numbers = []
        if let emergency = help.emergency.first {
            var number = Number(title: localized("pdf.emergency", emergency.display.asNumber))
            // 911 reaches everyone. Where it doesn't, say whom it reaches and give the others too.
            if emergency.service != .all {
                number.details = help.emergency.map { other in
                    [other.service?.title, other.display.asNumber].compactMap(\.self).joined(separator: ": ")
                }
                if help.emergency.count == 1, emergency.service == nil { number.details = [] }
            }
            numbers.append(number)
        }
        numbers += [help.main, help.text].compactMap(\.self).map(Self.number(for:))
        if help.showsFindAHelpline {
            numbers.append(Number(title: CrisisHelp.findAHelplineURL.host() ?? "", details: [CrisisHelp.findAHelplineURL.absoluteString]))
        }
    }

    private static func number(for line: CrisisLine) -> Number {
        let how = line.kind == .web ? line.url?.absoluteString ?? line.display : line.actionTitle
        return Number(title: line.name.asNumber, details: [how, line.openingHours].compactMap(\.self))
    }

    /// "Share as text". Empty sections are left out.
    var sharedText: String {
        let blocks = parts.filter { !$0.entries.isEmpty }.map { part in
            ([part.title] + part.entries.map { entry in
                // The free text has its own lines.
                part.title == parts.last?.title ? entry.text : "• " + Self.line(entry, separator: ": ")
            }).joined(separator: "\n")
        }
        return ([localized("pdf.title")] + blocks).joined(separator: "\n\n")
    }
}

extension String {
    /// A phone number, or a name that may begin with one. In Arabic, Hebrew, Persian and Urdu its parts would trade places without this.
    var asNumber: String { Locale.appLanguage.language.characterDirection == .rightToLeft ? isolated : self }

    nonisolated var hasRightToLeft: Bool {
        unicodeScalars.contains { (0x0590...0x08FF).contains($0.value) || (0xFB1D...0xFDFF).contains($0.value) || (0xFE70...0xFEFE).contains($0.value) }
    }
}
