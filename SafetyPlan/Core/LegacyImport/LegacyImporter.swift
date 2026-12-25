import Foundation

/// Brings a plan over from Safety Plan 1.x. Runs at every launch until it has succeeded once.
///
/// The old data is never changed or deleted, not even afterwards. Everything is added to the current plan and
/// saved first; only when it has been read back from the disk, word for word, is the import marked as done.
/// Stopping at any point is safe: the next run skips what is already there.
struct LegacyImporter {
    enum Outcome: Equatable, Sendable {
        /// There was no old plan, or it was imported at an earlier launch.
        case nothingToDo
        /// The old plan is in the store and on the disk.
        case imported
        /// Something could not be read or saved. What could be read is in the store. Tried again at the next
        /// launch (`problem.oldPlanTitle`).
        case incomplete
    }

    /// What earlier runs did. In its own file, beside the plan.
    nonisolated struct Record: Codable, Equatable, Sendable {
        var done = false
        /// Old entries that were already added, so that a retry doesn't bring back ones the person has
        /// changed or deleted since.
        var importedIDs: Set<String> = []
        var importedOther: String?
        /// The old app was used on this phone, even if its plan was empty.
        var oldAppWasUsed = false
        var stopsWhileOpening = 0
        var launchesSinceStop = 0
    }

    var defaults = LegacyDefaults.standard
    var databaseURL = URL.documentsDirectory.appending(path: "default.realm")
    var reader: any LegacyDatabaseReader = RealmDatabaseReader()
    var recordFolder = PlanFolder.standardURL
    var workFolder = URL.temporaryDirectory
    var file = SafeFile()
    var therapist = String(localized: "contact.therapist")
    var psychiatrist = String(localized: "contact.psychiatrist")

    /// How long the old database may take. Nobody waits longer for the crisis numbers, and the system stops an app that
    /// doesn't open within 20 seconds. A good database takes a fraction of a second.
    var patience: TimeInterval = 6

    /// After the app was stopped twice while opening the database, it is left alone for this many launches,
    /// so that a file that crashes the app can't keep anyone out of it.
    static let launchesToWait = 5

    private var recordURL: URL { recordFolder.appending(path: "import.json") }

    /// This file is there while the old database is being opened. Still there at the next launch: the app was stopped.
    /// A file of its own, because taking it away works on a full disk too.
    private var openingURL: URL { recordFolder.appending(path: "opening-old-plan") }

    /// False while the phone hasn't been unlocked since it started: then UserDefaults looks empty and the files can't
    /// be opened. Nobody may be taken for a new person yet.
    var canRead: Bool {
        guard defaults.canRead else { return false }
        return ![databaseURL, recordURL].contains { if case .unreadable = SafeFile.read($0) { true } else { false } }
    }

    /// Whether the old app was used here. Valid after `run`.
    var oldAppWasUsed: Bool { readRecord().oldAppWasUsed || hasTraces }

    private var hasTraces: Bool { defaults.hasTraces || !defaults.canRead || FileManager.default.fileExists(atPath: databaseURL.path) }

    /// Load the store first. `force` is for "Try again" and opens the database whatever happened before.
    @discardableResult
    func run(into store: PlanStore, force: Bool = false) -> Outcome {
        guard store.phase == .ready else { return .incomplete }
        // Never start over because the record can't be read right now.
        if case .unreadable = SafeFile.read(recordURL) { return .incomplete }
        var record = readRecord()
        // A lost plan, or a phone that kept only the record: bring the old plan back.
        let broughtWords = !record.importedIDs.isEmpty || !PlanText.isBlank(record.importedOther ?? "")
        if record.done, broughtWords, !store.hadPlan || store.notice == .lost { record = Record(oldAppWasUsed: record.oldAppWasUsed) }
        guard !record.done else { return .nothingToDo }

        record.oldAppWasUsed = record.oldAppWasUsed || hasTraces
        guard record.oldAppWasUsed else { return .nothingToDo }

        let (old, complete) = gather(&record, force: force)
        guard add(old, to: store, &record) else { return .incomplete }
        // From here on nobody asks the old data again, so the backup must have the old plan too.
        if complete { store.folder.backUpNow() }
        record.done = complete
        let recorded = write(record)
        return complete && recorded ? .imported : .incomplete
    }

    /// Reads everything there is. The second value is false if any part of it failed.
    private func gather(_ record: inout Record, force: Bool) -> (LegacyPlan, complete: Bool) {
        var old = LegacyPlan()
        var complete = defaults.canRead
        let hasDatabase = FileManager.default.fileExists(atPath: databaseURL.path)
        var contents: LegacyDatabaseContents?
        if hasDatabase {
            contents = readDatabase(&record, force: force)
            complete = complete && contents != nil
        } else if defaults.usesDatabase {
            complete = false
        }

        if defaults.usesDatabase {
            if let contents { old.addDatabase(contents) }
        } else {
            old.addNumberedKeys(defaults)
            // The old app was stopped while it filled its database for the first time. The keys above have
            // everything, but anything else in there is kept too.
            if let contents {
                var fromDatabase = LegacyPlan()
                fromDatabase.addDatabase(contents)
                let known = old.items
                old.items += fromDatabase.items.filter { !PlanMerge.isCovered($0, by: known) }
                old.other = PlanMerge.join(old.other, fromDatabase.other)
            }
        }
        if !defaults.combinedOldestContacts {
            old.addOldestContacts(defaults, therapist: therapist, psychiatrist: psychiatrist)
        }
        old.other = PlanMerge.join(defaults.text("other") ?? "", old.other)
        return (old, complete)
    }

    /// Opens a copy, never the original.
    private func readDatabase(_ record: inout Record, force: Bool) -> LegacyDatabaseContents? {
        if FileManager.default.fileExists(atPath: openingURL.path) {
            try? FileManager.default.removeItem(at: openingURL)
            record.stopsWhileOpening += 1
            record.launchesSinceStop = 0
        }
        if record.stopsWhileOpening >= 2, !force {
            record.launchesSinceStop += 1
            guard record.launchesSinceStop > Self.launchesToWait else { return nil }
            record.launchesSinceStop = 0
        }

        let folder = workFolder.appending(path: "OldPlan-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            let original = try Data(contentsOf: databaseURL)
            let copy = folder.appending(path: "copy.realm")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try original.write(to: copy, options: .completeFileProtectionUntilFirstUserAuthentication)
            guard try Data(contentsOf: copy) == original else { throw CocoaError(.fileWriteUnknown) }

            write(record)
            try? file.write(Data(), openingURL)
            // Some damaged files keep the database busy for a very long time. The mark stays then, as after a stop.
            guard let result = Self.wait(patience, for: { [reader] in try reader.read(copy: copy) }) else { return nil }
            try? FileManager.default.removeItem(at: openingURL)
            let contents = try result.get()
            record.stopsWhileOpening = 0
            return contents
        } catch {
            return nil
        }
    }

    nonisolated private final class Box<T: Sendable>: @unchecked Sendable { var result: Result<T, any Error>? }

    /// Runs `work` on another thread and waits for it, but not forever. Nil when it took too long: whatever comes of it
    /// later is ignored.
    private static func wait<T: Sendable>(_ seconds: TimeInterval, for work: @escaping @Sendable () throws -> T) -> Result<T, any Error>? {
        let box = Box<T>(), done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInteractive).async {
            box.result = Result { try work() }
            done.signal()
        }
        return done.wait(timeout: .now() + seconds) == .success ? box.result : nil
    }

    /// Merges, saves, reads back from the disk and compares. Returns false if any of it is not certain.
    private func add(_ old: LegacyPlan, to store: PlanStore, _ record: inout Record) -> Bool {
        let present = Set(store.plan.items.map(\.id))
        let new = old.items.filter { !record.importedIDs.contains($0.id) && !present.contains($0.id) }
        // The old text is added once. Later edits to it stand.
        let other = record.importedOther == old.other ? "" : old.other
        let before = store.plan
        let result = store.add(Plan(items: new, other: other))
        guard !store.hasUnsavedChanges else { return false }

        // An import that added nothing has nothing to check, but the plan file must exist to be counted on.
        let expected = store.plan
        if expected.hasSameContent(as: before), expected.isEmpty { record.importedOther = old.other; return true }
        guard case .plan(let saved) = store.folder.load(), saved.hasSameContent(as: expected) else { return false }
        for item in old.items where !record.importedIDs.contains(item.id) {
            let kept = saved.items.contains { $0.id == item.id && $0.text == item.text && $0.phone == item.phone }
                || PlanMerge.isCovered(item, by: saved.items)
                || present.contains(item.id)
            guard kept else { return false }
        }
        guard result.added.count + new.filter({ PlanMerge.isCovered($0, by: before.items) }).count == new.count else { return false }
        if !PlanText.isBlank(other), !PlanText.key(saved.other).contains(PlanText.key(other)) { return false }

        record.importedIDs.formUnion(old.items.map(\.id))
        record.importedOther = old.other
        return true
    }

    private func readRecord() -> Record {
        guard case .data(let data) = SafeFile.read(recordURL),
              let record = try? JSONDecoder().decode(Record.self, from: data) else { return Record() }
        return record
    }

    @discardableResult
    private func write(_ record: Record) -> Bool {
        do {
            try file.write(JSONEncoder().encode(record), recordURL)
            return true
        } catch {
            return false
        }
    }
}
