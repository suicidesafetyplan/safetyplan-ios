import CryptoKit
import Foundation

/// The old app's settings, only ever read.
nonisolated struct LegacyDefaults: @unchecked Sendable {
    // UserDefaults is documented as thread-safe.
    let defaults: UserDefaults
    /// The file behind `defaults`. An app that the system started before the first unlock can go on seeing empty
    /// UserDefaults, so the file has the last word.
    let file: URL?

    init(_ defaults: UserDefaults = .standard, file: URL? = nil) {
        (self.defaults, self.file) = (defaults, file)
    }

    /// The old app's own.
    static let standard = LegacyDefaults(.standard, file: file(of: Bundle.main.bundleIdentifier ?? ""))

    static func file(of suite: String) -> URL { URL.libraryDirectory.appending(path: "Preferences/\(suite).plist") }

    /// False when there are settings that can't be opened right now.
    var canRead: Bool {
        if let file, case .unreadable = SafeFile.read(file) { false } else { true }
    }

    private func value(_ key: String) -> Any? { defaults.object(forKey: key) ?? saved()[key] }

    private func saved() -> [String: Any] {
        guard let file, case .data(let data) = SafeFile.read(file) else { return [:] }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
    }

    static let slots = 1...9
    static let listKeys: [(key: String, section: PlanSection)] = [
        ("warningsign", .warningSigns), ("coping", .coping), ("reasonstolive", .reasonsToLive), ("placesfordistraction", .places),
    ]

    func text(_ key: String) -> String? {
        guard let value = defaults.string(forKey: key) ?? saved()[key] as? String, !PlanText.isBlank(value) else { return nil }
        return value
    }

    /// The lists were moved into the database (version 1.5 and later).
    var usesDatabase: Bool { defaults.bool(forKey: "didMigrateUserDefaultsToRealm") || saved()["didMigrateUserDefaultsToRealm"] as? Bool == true }

    /// The oldest contacts were already copied into the numbered ones.
    var combinedOldestContacts: Bool { value("contactscombined") != nil }

    /// Any trace of the old app, even with an empty plan.
    var hasTraces: Bool {
        let lists = Self.listKeys.map(\.key) + ["name", "number"]
        let keys = ["didMigrateUserDefaultsToRealm", "contactscombined", "other", "therapistnumber", "psychiatristnumber"]
            + (1...3).map { "friendsandfamily\($0)" } + lists.flatMap { key in Self.slots.map { "\(key)\($0)" } }
        let saved = saved()
        return keys.contains { defaults.object(forKey: $0) != nil || saved[$0] != nil }
    }
}

/// An old plan, gathered from wherever the old app versions kept it.
nonisolated struct LegacyPlan: Sendable {
    var items: [PlanItem] = []
    var other = ""

    var isEmpty: Bool { items.isEmpty && PlanText.isBlank(other) }

    /// Rule 1: with the marker, lists and contacts come from the database alone.
    mutating func addDatabase(_ contents: LegacyDatabaseContents) {
        let sections: [Int: PlanSection] = [1: .warningSigns, 2: .coping, 3: .reasonsToLive, 4: .places]
        for (index, item) in contents.items.enumerated() {
            if let section = sections[item.type] {
                add(PlanItem(id: item.id, section: section, text: item.text), key: "item\(index)")
            } else {
                // The old app never wrote another type. If one turns up, its words are kept.
                other = PlanMerge.join(other, item.text)
            }
        }
        for (index, contact) in contents.contacts.enumerated() {
            add(PlanItem(id: contact.id, section: .contacts, text: contact.name, phone: contact.number), key: "contact\(index)")
        }
    }

    /// Rule 2: before the database, one key for each slot. Slots can have gaps.
    mutating func addNumberedKeys(_ defaults: LegacyDefaults) {
        for (key, section) in LegacyDefaults.listKeys {
            for slot in LegacyDefaults.slots {
                if let text = defaults.text("\(key)\(slot)") { add(PlanItem(id: "", section: section, text: text), key: "\(key)\(slot)") }
            }
        }
        for slot in LegacyDefaults.slots {
            add(PlanItem(id: "", section: .contacts, text: defaults.text("name\(slot)") ?? "", phone: defaults.text("number\(slot)")),
                key: "name\(slot)")
        }
    }

    /// Rule 4: contacts from before 2015, which the 2020 version stopped reading.
    mutating func addOldestContacts(_ defaults: LegacyDefaults, therapist: String, psychiatrist: String) {
        var oldest: [(key: String, item: PlanItem)] = (1...3).compactMap { slot in
            let key = "friendsandfamily\(slot)"
            return defaults.text(key).map { (key, PlanItem(id: "", section: .contacts, text: $0)) }
        }
        for (key, name) in [("therapistnumber", therapist), ("psychiatristnumber", psychiatrist)] {
            // The id is the same in every language, or a contact deleted since would come back after a change of language.
            if let number = defaults.text(key) {
                let id = Self.id(from: [key, key == "therapistnumber" ? "Therapist" : "Psychiatrist", number])
                oldest.append((key, PlanItem(id: id, section: .contacts, text: name, phone: number)))
            }
        }
        let known = items
        for (key, item) in oldest where !PlanMerge.isCovered(item, by: known) { add(item, key: key) }
    }

    /// Keeps the text exactly as it was. The id is the old one, or one made from the key and the words, so
    /// that reading the same old plan again gives the same ids.
    private mutating func add(_ item: PlanItem, key: String) {
        guard !item.isBlank else { return }
        var item = item
        if PlanText.isBlank(item.phone ?? "") { item.phone = nil }
        let id = UUID(uuidString: item.id)?.uuidString
        if let id, !items.contains(where: { $0.id == id }) {
            item.id = id
        } else {
            item.id = Self.id(from: [key, item.text, item.phone ?? ""])
        }
        items.append(item)
    }

    private static func id(from parts: [String]) -> String {
        var bytes = Array(SHA256.hash(data: Data(parts.joined(separator: "\u{0}").utf8)).prefix(16))
        bytes[6] = bytes[6] & 0x0F | 0x80
        bytes[8] = bytes[8] & 0x3F | 0x80
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }.uuidString
    }
}
