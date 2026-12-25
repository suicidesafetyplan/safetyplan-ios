import Foundation
import Testing
@testable import SafetyPlan

/// Real files written by Realm 3.17.3, the version in Safety Plan 1.5 and 1.6 (see shared/fixtures/realm/README.md).
struct RealmReaderTests {
    let sandbox: Sandbox

    init() throws {
        sandbox = try Sandbox()
        try FileManager.default.createDirectory(at: sandbox.documents, withIntermediateDirectories: true)
    }

    private func read(_ name: String) throws -> LegacyDatabaseContents {
        let copy = sandbox.url.appending(path: UUID().uuidString + ".realm")
        try Fixtures.data("realm/\(name).realm").write(to: copy)
        return try RealmDatabaseReader().read(copy: copy)
    }

    static let long = String(repeating: "A long reason. ", count: 2000)
    static let items: [(Int, String)] = [(1, "Not sleeping"), (1, "Skipping meals 🌞"), (1, "Pacing"), (2, "Walk around the block"), (2, "المشي مع صديق"),
                                         (2, " Music "), (3, "👨‍👩‍👧 family"), (3, long), (4, "The library"), (4, "The library")]
    static let contacts: [LegacyDatabaseContents.Contact] = [
        ("Sam", "555 010 0123"), ("Dana", ""), ("", "(555) 010-0199"), ("Dr. Lée 💙", "+1 555 0100 x4"),
    ].enumerated().map { .init(id: String(format: "00000000-0000-4000-9000-%012X", $0 + 11), name: $1.0, number: $1.1) }

    /// Written with the old app's own classes, so every column is exactly as in 1.6.
    @Test func readsAFullPlanFrom16() throws {
        let contents = try read("full-1.6")
        #expect(contents.items.map(\.type) == Self.items.map(\.0))
        #expect(contents.items.map(\.text) == Self.items.map(\.1))
        #expect(contents.items.map(\.id) == (1...10).map { String(format: "00000000-0000-4000-9000-%012X", $0) })
        #expect(contents.contacts == Self.contacts)
    }

    /// After an edit the old app deletes a section's rows and writes them again.
    @Test func readsAnEditedPlanFrom16() throws {
        let contents = try read("edited-1.6")
        #expect(contents.items.filter { $0.type == 1 }.map(\.text).sorted() == ["Pacing", "Skipping meals 🌞"])
        #expect(contents.items.count == 9 && contents.contacts.map(\.name) == Self.contacts.map(\.name))
    }

    @Test func readsAnEmptyPlanFrom16() throws { #expect(try read("empty-1.6") == LegacyDatabaseContents()) }

    /// The sample in the brief: 12 items and 1 contact, with columns that allow null.
    @Test func readsTheBriefsSample() throws {
        let contents = try read("nullable-columns")
        #expect(contents.items.map(\.text) == (1...4).flatMap { type in (0..<3).map { "Test item \(type)-\($0) 🌞" } })
        #expect(contents.contacts.map(\.name) == ["Test Person"] && contents.contacts.map(\.number) == ["555 0100"])
    }

    /// The first commit with Realm had one column less for contacts. It was never released.
    @Test func readsTheFirstSchema() throws {
        let contents = try read("first-schema")
        #expect(contents.items.count == 9 && contents.contacts == Self.contacts.enumerated().map { .init(id: String(format: "00000000-0000-4000-9000-%012X", $0 + 11), name: $1.name, number: $1.number) })
    }

    // MARK: Never "done" with something missing

    @Test(arguments: ["missing-column", "wrong-type"]) func refusesOtherColumns(_ name: String) {
        #expect(throws: (any Error).self) { try read(name) }
    }

    /// With Swift model classes, Realm 10.48.1 opened old files, counted every row and gave back empty text.
    /// A count alone would have called that a success. The reader asks the database how many rows have text.
    @Test func noticesBlankText() {
        let whole = [["name": "A"], ["name": ""], ["name": "B"]], blank = [["name": ""], ["name": ""], ["name": ""]]
        #expect(LegacyRealmReader.rows(whole, haveCount: 3, withText: 2, under: "name"))
        #expect(!LegacyRealmReader.rows(blank, haveCount: 3, withText: 2, under: "name"))
        #expect(!LegacyRealmReader.rows([["name": "A"], ["name": ""], ["name": ""]], haveCount: 3, withText: 2, under: "name"))
        #expect(!LegacyRealmReader.rows([["name": "A"], ["name": "B"]], haveCount: 3, withText: 2, under: "name"))
        #expect(!LegacyRealmReader.rows([[:], [:], [:]], haveCount: 3, withText: 2, under: "name"))
    }

    @Test func refusesDamagedFiles() throws {
        let whole = try Fixtures.data("realm/full-1.6.realm")
        var noHeader = whole
        noHeader.replaceSubrange(0..<24, with: Data(count: 24))
        let damaged = [Data(), Data("not a database".utf8), Data(count: 4096), whole.prefix(1000), whole.prefix(whole.count / 2), noHeader]
        for (index, data) in damaged.enumerated() {
            let copy = sandbox.url.appending(path: "damaged\(index).realm")
            try data.write(to: copy)
            #expect(throws: (any Error).self, "damaged \(index)") { try RealmDatabaseReader().read(copy: copy) }
        }
    }

    // MARK: The whole way, with the real reader

    private var importer: LegacyImporter {
        LegacyImporter(defaults: LegacyDefaults(sandbox.defaults), databaseURL: sandbox.database, recordFolder: sandbox.plan,
                       workFolder: sandbox.temporary, therapist: "Therapist", psychiatrist: "Psychiatrist")
    }

    @Test func importsAPlanFrom16AndLeavesTheFileAlone() throws {
        let original = try Fixtures.data("realm/full-1.6.realm")
        try original.write(to: sandbox.database)
        try Data("lock".utf8).write(to: sandbox.documents.appending(path: "default.realm.lock"))
        sandbox.defaults.set(true, forKey: "didMigrateUserDefaultsToRealm")
        sandbox.defaults.set("Notes", forKey: "other")
        #expect(importer.run(into: sandbox.store()) == .imported)

        let plan = sandbox.store().plan
        let sections: [PlanSection] = [.warningSigns, .coping, .reasonsToLive, .places]
        #expect(plan.words == Self.items.map { Words(sections[$0.0 - 1], $0.1) }
            + Self.contacts.map { Words(.contacts, $0.name, $0.number.isEmpty ? nil : $0.number) })
        #expect(plan.other == "Notes")
        #expect(try Data(contentsOf: sandbox.database) == original)
        #expect(sandbox.files(in: sandbox.documents) == ["default.realm", "default.realm.lock"])
        #expect(sandbox.files(in: sandbox.temporary) == [])
        #expect(importer.run(into: sandbox.store()) == .nothingToDo)
    }

    @Test func damagedDatabaseThenAGoodOne() throws {
        let original = try Fixtures.data("realm/full-1.6.realm")
        try original.prefix(2000).write(to: sandbox.database)
        sandbox.defaults.set(true, forKey: "didMigrateUserDefaultsToRealm")
        let store = sandbox.store()
        #expect(importer.run(into: store) == .incomplete)
        #expect(try Data(contentsOf: sandbox.database) == original.prefix(2000))
        store.add("Added since", to: .coping)
        try original.write(to: sandbox.database)
        #expect(importer.run(into: sandbox.store()) == .imported)
        #expect(sandbox.store().plan.items.count == 15 && sandbox.store().plan.items[0].text == "Added since")
    }
}
