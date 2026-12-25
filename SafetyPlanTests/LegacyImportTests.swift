import Foundation
import Testing
@testable import SafetyPlan

nonisolated final class FakeReader: LegacyDatabaseReader, @unchecked Sendable {
    var contents: LegacyDatabaseContents?
    var reads = 0
    var copies: [URL] = []

    init(_ contents: LegacyDatabaseContents?) { self.contents = contents }

    func read(copy: URL) throws -> LegacyDatabaseContents {
        reads += 1
        copies.append(copy)
        try Data("changed by the reader".utf8).write(to: copy)
        guard let contents else { throw CocoaError(.fileReadCorruptFile) }
        return contents
    }
}

struct LegacyImportTests {
    let sandbox: Sandbox
    let database = Data("the old database".utf8)

    init() throws {
        sandbox = try Sandbox()
        try FileManager.default.createDirectory(at: sandbox.documents, withIntermediateDirectories: true)
    }

    nonisolated static let sample = LegacyDatabaseContents(
        items: [.init(id: "00000000-0000-4000-9000-000000000001", type: 1, text: "Not sleeping"),
                .init(id: "00000000-0000-4000-9000-000000000002", type: 2, text: "Walk 🌞"),
                .init(id: "00000000-0000-4000-9000-000000000003", type: 2, text: "Walk 🌞"),
                .init(id: "00000000-0000-4000-9000-000000000004", type: 3, text: String(repeating: "Long. ", count: 5000)),
                .init(id: "00000000-0000-4000-9000-000000000005", type: 4, text: " Library ")],
        contacts: [.init(id: "00000000-0000-4000-9000-000000000006", name: "Sam", number: "555 0100"),
                   .init(id: "00000000-0000-4000-9000-000000000007", name: "Dana", number: ""),
                   .init(id: "00000000-0000-4000-9000-000000000008", name: "", number: "555 0101"),
                   .init(id: "00000000-0000-4000-9000-000000000009", name: "", number: " ")])

    nonisolated static let sampleWords = [Words(.warningSigns, "Not sleeping"), Words(.coping, "Walk 🌞"), Words(.coping, "Walk 🌞"),
                              Words(.reasonsToLive, String(repeating: "Long. ", count: 5000)), Words(.places, " Library "),
                              Words(.contacts, "Sam", "555 0100"), Words(.contacts, "Dana"), Words(.contacts, "", "555 0101")]

    private func importer(_ reader: any LegacyDatabaseReader = FakeReader(nil), file: SafeFile = SafeFile()) -> LegacyImporter {
        LegacyImporter(defaults: LegacyDefaults(sandbox.defaults), databaseURL: sandbox.database, reader: reader,
                       recordFolder: sandbox.plan, workFolder: sandbox.temporary, file: file, therapist: "Therapist", psychiatrist: "Psychiatrist")
    }

    private func setUpDatabase() throws {
        sandbox.defaults.set(true, forKey: "didMigrateUserDefaultsToRealm")
        try database.write(to: sandbox.database)
    }

    private func oldDataIsUntouched() -> Bool {
        (try? Data(contentsOf: sandbox.database)) == database && sandbox.files(in: sandbox.documents) == ["default.realm"]
            && sandbox.files(in: sandbox.temporary) == []
    }

    // MARK: Where the data is

    @Test func nobodyHereBefore() {
        let store = sandbox.store()
        #expect(importer().run(into: store) == .nothingToDo)
        #expect(!importer().oldAppWasUsed && !store.hadPlan)
        #expect(sandbox.files(in: sandbox.plan) == [])
    }

    /// Rules 1, 3, 5 and 6.
    @Test func readsTheDatabase() throws {
        try setUpDatabase()
        // Left from before 2020. The person may have deleted these since.
        sandbox.defaults.set("Deleted long ago", forKey: "warningsign1")
        sandbox.defaults.set("Deleted", forKey: "name1")
        sandbox.defaults.set("contacts were combined", forKey: "contactscombined")
        sandbox.defaults.set("Old notes\n🌞", forKey: "other")
        let reader = FakeReader(Self.sample)
        #expect(importer(reader).run(into: sandbox.store()) == .imported)
        let store = sandbox.store()
        #expect(store.plan.words == Self.sampleWords)
        #expect(store.plan.items.first?.id == Self.sample.items[0].id)
        #expect(store.plan.other == "Old notes\n🌞")
        #expect(reader.copies.allSatisfy { !$0.path.hasPrefix(sandbox.documents.path) })
        #expect(oldDataIsUntouched())
        #expect(importer().oldAppWasUsed)
    }

    /// Rule 2, with gaps, blanks, emoji, and contacts missing a part.
    @Test func readsTheNumberedKeys() {
        for (key, value) in ["warningsign1": "A", "warningsign4": "B 🌞", "warningsign9": "C", "warningsign2": "", "warningsign3": "  ",
                             "coping5": "Walk", "reasonstolive9": "Sister", "placesfordistraction2": "Park", "name1": "Sam", "number1": "555 0100",
                             "name3": "Dana", "number7": "555 0101", "name9": "Lee", "number9": "", "other": "Notes", "contactscombined": "done"] {
            sandbox.defaults.set(value, forKey: key)
        }
        let before = sandbox.defaults.dictionaryRepresentation() as NSDictionary
        #expect(importer().run(into: sandbox.store()) == .imported)
        let store = sandbox.store()
        #expect(store.plan.words == [Words(.warningSigns, "A"), Words(.warningSigns, "B 🌞"), Words(.warningSigns, "C"), Words(.coping, "Walk"),
                                     Words(.reasonsToLive, "Sister"), Words(.places, "Park"), Words(.contacts, "Sam", "555 0100"),
                                     Words(.contacts, "Dana"), Words(.contacts, "", "555 0101"), Words(.contacts, "Lee")])
        #expect(store.plan.other == "Notes")
        #expect(sandbox.defaults.dictionaryRepresentation() as NSDictionary == before)
    }

    /// Rule 4: with either kind of storage.
    @Test(arguments: [true, false]) func recoversTheOldestContacts(usesDatabase: Bool) throws {
        for (key, value) in ["friendsandfamily1": "Sam", "friendsandfamily3": "Mum", "therapistnumber": "555 0111", "psychiatristnumber": "(555) 0100"] {
            sandbox.defaults.set(value, forKey: key)
        }
        var contents = LegacyDatabaseContents()
        if usesDatabase {
            try setUpDatabase()
            contents.contacts = [.init(id: "", name: "Sam", number: "555 0100")]
        } else {
            sandbox.defaults.set("Sam", forKey: "name1")
            sandbox.defaults.set("555 0100", forKey: "number1")
        }
        #expect(importer(FakeReader(contents)).run(into: sandbox.store()) == .imported)
        #expect(sandbox.store().plan.words == [Words(.contacts, "Sam", "555 0100"), Words(.contacts, "Mum"), Words(.contacts, "Therapist", "555 0111"),
                                               Words(.contacts, "Psychiatrist", "(555) 0100")])
    }

    @Test func skipsTheOldestContactsWhenTheyWereCombined() {
        sandbox.defaults.set("done", forKey: "contactscombined")
        sandbox.defaults.set("Sam", forKey: "friendsandfamily1")
        #expect(importer().run(into: sandbox.store()) == .imported)
        #expect(sandbox.store().plan.isEmpty)
        #expect(importer().oldAppWasUsed)
    }

    /// The old app was stopped while it filled the database for the first time.
    @Test func halfMovedToTheDatabase() throws {
        try database.write(to: sandbox.database)
        sandbox.defaults.set("Not sleeping", forKey: "warningsign1")
        sandbox.defaults.set("Pacing", forKey: "warningsign2")
        let half = LegacyDatabaseContents(items: [.init(id: UUID().uuidString, type: 1, text: "Not sleeping")])
        #expect(importer(FakeReader(half)).run(into: sandbox.store()) == .imported)
        #expect(sandbox.store().plan.words == [Words(.warningSigns, "Not sleeping"), Words(.warningSigns, "Pacing")])
    }

    @Test func emptyOldPlan() throws {
        try setUpDatabase()
        #expect(importer(FakeReader(LegacyDatabaseContents())).run(into: sandbox.store()) == .imported)
        #expect(sandbox.store().plan.isEmpty && importer().oldAppWasUsed)
        let reader = FakeReader(LegacyDatabaseContents())
        #expect(importer(reader).run(into: sandbox.store()) == .nothingToDo)
        #expect(reader.reads == 0)
    }

    @Test func wordsOfAnUnknownTypeAreKept() throws {
        try setUpDatabase()
        let odd = LegacyDatabaseContents(items: [.init(id: "not a uuid", type: 9, text: "Odd"), .init(id: "same", type: 1, text: "A"), .init(id: "same", type: 1, text: "B")])
        #expect(importer(FakeReader(odd)).run(into: sandbox.store()) == .imported)
        #expect(sandbox.store().plan.words == [Words(.warningSigns, "A"), Words(.warningSigns, "B")] && sandbox.store().plan.other == "Odd")
    }

    // MARK: Once only

    @Test func secondLaunchImportsNothing() throws {
        try setUpDatabase()
        sandbox.defaults.set("Notes", forKey: "other")
        let store = sandbox.store()
        #expect(importer(FakeReader(Self.sample)).run(into: store) == .imported)
        // Both in the same launch and in the next one.
        #expect(importer(FakeReader(Self.sample)).run(into: store) == .nothingToDo)
        store.delete(store.plan.items[0].id)
        store.setOther("")
        let reader = FakeReader(Self.sample)
        let next = sandbox.store()
        #expect(importer(reader).run(into: next) == .nothingToDo)
        #expect(reader.reads == 0 && next.plan.words == Array(Self.sampleWords.dropFirst()) && next.plan.other == "")
    }

    // MARK: Failures. Rules 7 and 8

    @Test func damagedDatabaseThenNewWordsThenRetry() throws {
        try setUpDatabase()
        sandbox.defaults.set("Old notes", forKey: "other")
        sandbox.defaults.set("Deleted long ago", forKey: "warningsign1")
        let store = sandbox.store()
        #expect(importer(FakeReader(nil)).run(into: store) == .incomplete)
        #expect(store.plan.isEmpty == false && store.plan.other == "Old notes", "What could be read is shown")
        #expect(store.plan.items.isEmpty, "Never the old numbered keys")
        #expect(oldDataIsUntouched())

        store.add("Walk 🌞", to: .coping)
        store.add("New idea", to: .coping)
        store.setOther("Old notes, edited")

        let next = sandbox.store()
        #expect(importer(FakeReader(Self.sample)).run(into: next) == .imported)
        let words = sandbox.store().plan.words
        #expect(words.prefix(2) == [Words(.coping, "Walk 🌞"), Words(.coping, "New idea")], "New words first and untouched")
        #expect(Set(words).isSuperset(of: Self.sampleWords))
        #expect(words.filter { $0.text == "Walk 🌞" }.count == 1, "Already there")
        #expect(sandbox.store().plan.other == "Old notes, edited")
        #expect(importer(FakeReader(Self.sample)).run(into: sandbox.store()) == .nothingToDo)
    }

    /// Something imported at the first try was changed and deleted before the second.
    @Test func retryDoesNotUndoEdits() throws {
        try setUpDatabase()
        for (slot, name) in ["Mum", "Dad"].enumerated() { sandbox.defaults.set(name, forKey: "friendsandfamily\(slot + 1)") }
        let store = sandbox.store()
        #expect(importer(FakeReader(nil)).run(into: store) == .incomplete)
        #expect(store.plan.words == [Words(.contacts, "Mum"), Words(.contacts, "Dad")])
        store.update(store.plan.items[0].id, text: "Mama", phone: "555 0199")
        store.delete(store.plan.items[1].id)
        #expect(importer(FakeReader(Self.sample)).run(into: sandbox.store()) == .imported)
        #expect(sandbox.store().plan.words == [Words(.contacts, "Mama", "555 0199")] + Self.sampleWords)
    }

    @Test func databaseIsGone() {
        sandbox.defaults.set(true, forKey: "didMigrateUserDefaultsToRealm")
        sandbox.defaults.set("Notes", forKey: "other")
        #expect(importer().run(into: sandbox.store()) == .incomplete)
        #expect(sandbox.store().plan.other == "Notes")
    }

    @Test func planCantBeReadYet() throws {
        try setUpDatabase()
        let store = sandbox.store(load: false)
        let reader = FakeReader(Self.sample)
        #expect(importer(reader).run(into: store) == .incomplete)
        #expect(reader.reads == 0)
    }

    /// The disk fills up, or the app is killed, at each write in turn. The next launch has everything once.
    @Test(arguments: 0...8) func stoppedAtAnyWrite(_ write: Int) throws {
        try setUpDatabase()
        sandbox.defaults.set("Notes", forKey: "other")
        let disk = FakeDisk()
        let store = sandbox.store(disk.file)
        disk.fail(after: write)
        let outcome = importer(FakeReader(Self.sample), file: disk.file).run(into: store)
        #expect(store.plan.words == Self.sampleWords, "On screen, saved or not")
        let onDisk = sandbox.store()
        #expect(onDisk.plan.isEmpty || onDisk.plan.words == Self.sampleWords, "All or nothing")
        if outcome == .imported { #expect(onDisk.plan.words == Self.sampleWords) }

        #expect([.imported, .nothingToDo].contains(importer(FakeReader(Self.sample)).run(into: onDisk)))
        #expect(sandbox.store().plan.words == Self.sampleWords && sandbox.store().plan.other == "Notes")
        #expect(oldDataIsUntouched())
    }

    /// A database that crashes the app is left alone after the second time, and tried again later.
    @Test func databaseThatCrashesTheApp() throws {
        try setUpDatabase()
        /// The mark a crash leaves: written before opening, never taken away.
        func crash() throws { try SafeFile.writeToDisk(Data(), to: sandbox.plan.appending(path: "opening-old-plan")) }
        let reader = FakeReader(nil)
        try crash()
        importer(reader).run(into: sandbox.store())
        #expect(reader.reads == 1, "Once can be bad luck")
        try crash()
        for _ in 0..<LegacyImporter.launchesToWait { #expect(importer(reader).run(into: sandbox.store()) == .incomplete) }
        #expect(reader.reads == 1, "Left alone")
        #expect(importer(reader).run(into: sandbox.store(), force: true) == .incomplete)
        #expect(reader.reads == 2, "Try again always tries")
        reader.contents = Self.sample
        for _ in 0...LegacyImporter.launchesToWait { importer(reader).run(into: sandbox.store()) }
        #expect(sandbox.store().plan.words == Self.sampleWords)
    }

    /// Some damaged databases take minutes. The app opens without them.
    @Test func databaseThatNeverAnswers() throws {
        try setUpDatabase()
        sandbox.defaults.set("Notes", forKey: "other")
        struct Slow: LegacyDatabaseReader {
            func read(copy: URL) throws -> LegacyDatabaseContents {
                Thread.sleep(forTimeInterval: 1)
                return LegacyImportTests.sample
            }
        }
        var slow = importer(Slow())
        slow.patience = 0.1
        for _ in 0..<3 { #expect(slow.run(into: sandbox.store()) == .incomplete) }
        #expect(sandbox.store().plan.other == "Notes" && sandbox.store().plan.items.isEmpty)
        #expect(importer(FakeReader(Self.sample)).run(into: sandbox.store(), force: true) == .imported)
        #expect(sandbox.store().plan.words == Self.sampleWords)
    }

    /// The guard is on the disk before the database is opened.
    @Test func recordsThatItIsOpening() throws {
        try setUpDatabase()
        struct Spy: LegacyDatabaseReader {
            var record: URL
            func read(copy: URL) throws -> LegacyDatabaseContents {
                guard FileManager.default.fileExists(atPath: record.path) else { throw CocoaError(.featureUnsupported) }
                return LegacyImportTests.sample
            }
        }
        #expect(importer(Spy(record: sandbox.plan.appending(path: "opening-old-plan"))).run(into: sandbox.store()) == .imported)
        #expect(!sandbox.files(in: sandbox.plan).contains("opening-old-plan"))
    }

    /// If the new plan is ever lost, the old one is still there to bring back.
    @Test func lostPlanBringsTheOldOneBack() throws {
        try setUpDatabase()
        #expect(importer(FakeReader(Self.sample)).run(into: sandbox.store()) == .imported)
        for name in ["plan.json", "plan.backup.json"] { try Data("x".utf8).write(to: sandbox.plan.appending(path: name)) }
        let store = sandbox.store()
        #expect(store.notice == .lost)
        #expect(importer(FakeReader(Self.sample)).run(into: store) == .imported)
        #expect(sandbox.store().plan.words == Self.sampleWords)
    }

    /// The plan file is damaged right after a second try brought the old plan in. The backup has the old plan too.
    @Test func backupHasTheImportedPlan() throws {
        try setUpDatabase()
        let store = sandbox.store()
        #expect(importer(FakeReader(nil)).run(into: store) == .incomplete)
        store.add("New idea", to: .coping)
        #expect(importer(FakeReader(Self.sample)).run(into: sandbox.store()) == .imported)
        try Data("x".utf8).write(to: sandbox.plan.appending(path: "plan.json"))
        let next = sandbox.store()
        importer(FakeReader(Self.sample)).run(into: next)
        #expect(next.plan.words == [Words(.coping, "New idea")] + Self.sampleWords)
    }

    /// A disk that fills up while the old plan is read is not a crash. The old plan stays on the screen at every launch.
    @Test func fullDiskIsNotACrash() throws {
        try setUpDatabase()
        for _ in 0..<4 {
            let disk = FakeDisk(), store = sandbox.store(disk.file)
            disk.fail(after: 1)
            #expect(importer(FakeReader(Self.sample), file: disk.file).run(into: store) == .incomplete)
            #expect(store.plan.words == Self.sampleWords)
        }
    }

    @Test func aContactDeletedAfterADamagedImportStaysDeletedInAnotherLanguage() throws {
        try setUpDatabase()
        for (key, value) in ["therapistnumber": "555 0111", "psychiatristnumber": "555 0112"] { sandbox.defaults.set(value, forKey: key) }
        let store = sandbox.store()
        #expect(importer().run(into: store) == .incomplete)
        #expect(store.items(in: .contacts).map(\.text) == ["Therapist", "Psychiatrist"])
        store.delete(try #require(store.items(in: .contacts).first).id)
        var translated = importer()
        (translated.therapist, translated.psychiatrist) = ("Terapeuta", "Psiquiatra")
        let later = sandbox.store()
        #expect(translated.run(into: later) == .incomplete)
        #expect(later.items(in: .contacts).map(\.text) == ["Psychiatrist"])
    }
}
