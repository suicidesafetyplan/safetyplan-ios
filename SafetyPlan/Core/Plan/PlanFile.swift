import Foundation

/// Why a file can't be used. The words for people are `import.badFileText` and `import.newerFileText`.
nonisolated enum PlanFileProblem: Error, Equatable, Sendable {
    /// Another kind of file.
    case notAPlan
    case damaged
    case newerVersion
    case tooBig
    case unreadable
}

/// The plan file, the same in both apps and used for storage and export. The rules are tested against
/// `shared/fixtures/plans/`.
nonisolated enum PlanFile {
    static let format = "safetyplan"
    static let version = 1

    static func encode(_ plan: Plan) throws -> Data {
        struct Item: Encodable { var id, section, text: String; var phone: String? }
        struct File: Encodable { var format: String; var version: Int; var updated: String; var items: [Item]; var other: String }
        let file = File(format: format, version: version, updated: (plan.updated ?? Date()).formatted(.iso8601),
                        items: plan.items.map { Item(id: $0.id, section: $0.section.rawValue, text: $0.text, phone: $0.phone) },
                        other: plan.other)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(file)
    }

    /// Reads a plan, or says why not. Nothing is ever dropped quietly: a value of the wrong kind or a section
    /// this version doesn't know refuses the whole file. Only entries with nothing in them are left out.
    static func decode(_ data: Data) throws(PlanFileProblem) -> Plan {
        let body = data.starts(with: [0xEF, 0xBB, 0xBF]) ? Data(data.dropFirst(3)) : data
        guard let json = try? JSONSerialization.jsonObject(with: body) else { throw .damaged }
        guard let file = json as? [String: Any], file["format"] as? String == format else { throw .notAPlan }
        guard let number = file["version"] as? NSNumber, !isBool(number) else { throw .damaged }
        guard number.doubleValue <= Double(version) else { throw .newerVersion }
        guard number.doubleValue == Double(version), let rows = file["items"] as? [Any] else { throw .damaged }

        var plan = Plan()
        plan.other = try text(file["other"])
        plan.updated = (file["updated"] as? String).flatMap(date)
        var ids = Set<String>()
        for row in rows {
            guard let row = row as? [String: Any],
                  let section = (row["section"] as? String).flatMap(PlanSection.init) else { throw .damaged }
            let phone = try text(row["phone"])
            var item = PlanItem(id: "", section: section, text: try text(row["text"]), phone: PlanText.isBlank(phone) ? nil : phone)
            if item.isBlank { continue }
            item.id = (row["id"] as? String).flatMap(UUID.init)?.uuidString ?? UUID().uuidString
            while !ids.insert(item.id).inserted { item.id = UUID().uuidString }
            plan.items.append(item)
        }
        return plan
    }

    /// Missing or null is empty. Anything else that isn't text is damage.
    private static func text(_ value: Any?) throws(PlanFileProblem) -> String {
        if value == nil || value is NSNull { return "" }
        guard let text = value as? String else { throw .damaged }
        return text
    }

    private static func isBool(_ number: NSNumber) -> Bool { CFGetTypeID(number) == CFBooleanGetTypeID() }

    private static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: .iso8601)) ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}
