import Foundation

/// What the old app's database held.
nonisolated struct LegacyDatabaseContents: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        var id: String
        /// 1 warning sign, 2 coping, 3 reason to live, 4 place.
        var type: Int
        var text: String
    }

    struct Contact: Equatable, Sendable {
        var id: String
        var name: String
        var number: String
    }

    var items: [Item] = []
    var contacts: [Contact] = []
}

/// Reads the old database. It must throw if there is anything it couldn't read.
nonisolated protocol LegacyDatabaseReader: Sendable {
    /// `copy` is a copy made for this call. The reader may change it.
    func read(copy: URL) throws -> LegacyDatabaseContents
}

nonisolated struct RealmDatabaseReader: LegacyDatabaseReader {
    func read(copy: URL) throws -> LegacyDatabaseContents {
        let tables = try LegacyRealmReader.readCopy(at: copy)
        guard let items = tables["items"], let contacts = tables["contacts"] else { throw CocoaError(.fileReadCorruptFile) }
        func text(_ row: [String: Any], _ key: String) throws -> String {
            guard let value = row[key] as? String else { throw CocoaError(.fileReadCorruptFile) }
            return value
        }
        return try LegacyDatabaseContents(
            items: items.map { row in
                guard let type = row["type"] as? Int else { throw CocoaError(.fileReadCorruptFile) }
                return try .init(id: text(row, "id"), type: type, text: text(row, "name"))
            },
            contacts: contacts.map { row in
                try .init(id: text(row, "id"), name: text(row, "name"), number: text(row, "number"))
            })
    }
}
