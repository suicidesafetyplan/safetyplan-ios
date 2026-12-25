import Foundation
import Testing
@testable import SafetyPlan

struct PlanStoreTests {
    let sandbox: Sandbox
    init() throws { sandbox = try Sandbox() }

    private var planURL: URL { sandbox.plan.appending(path: "plan.json") }
    private var backupURL: URL { sandbox.plan.appending(path: "plan.backup.json") }

    @Test func startsEmpty() {
        let store = sandbox.store()
        #expect(store.phase == .ready && store.plan.isEmpty && !store.hadPlan && store.notice == nil)
        #expect(sandbox.files(in: sandbox.plan) == [])
    }

    @Test func savesEveryChangeAtOnce() throws {
        let store = sandbox.store()
        store.add("  Not sleeping \n", to: .warningSigns)
        let sam = try #require(store.add("Sam", phone: " 555 0100 ", to: .contacts))
        store.add("", phone: "555 0101", to: .contacts)
        store.add("   ", to: .coping)
        store.setOther("Notes 🌞")
        #expect(sandbox.store().plan.words == [Words(.warningSigns, "Not sleeping"), Words(.contacts, "Sam", "555 0100"), Words(.contacts, "", "555 0101")])
        #expect(sandbox.store().plan.other == "Notes 🌞")

        store.update(sam.id, text: "Samuel", phone: nil)
        #expect(sandbox.store().items(in: .contacts).first == PlanItem(id: sam.id, section: .contacts, text: "Samuel"))
        #expect(sandbox.store().contactsWithNumber.map(\.displayName) == ["555 0101"])
        store.update(sam.id, text: " ", phone: "")
        #expect(sandbox.store().items(in: .contacts).count == 1)
    }

    /// The old app forgot to save this (issue 34).
    @Test func deletingTheLastEntryIsSaved() throws {
        let store = sandbox.store()
        let item = try #require(store.add("Walk", to: .coping))
        store.delete(item.id)
        let again = sandbox.store()
        #expect(again.plan.isEmpty && again.hadPlan)

        store.add("Music", to: .coping)
        store.setItems([], in: .coping)
        #expect(sandbox.store().plan.isEmpty)
    }

    @Test func reordersInsideASection() {
        let store = sandbox.store()
        for (section, text) in [(PlanSection.coping, "1"), (.places, "a"), (.coping, "2"), (.coping, "3"), (.places, "b")] { store.add(text, to: section) }
        store.move(in: .coping, from: [2], to: 0)
        #expect(sandbox.store().items(in: .coping).map(\.text) == ["3", "1", "2"])
        #expect(sandbox.store().items(in: .places).map(\.text) == ["a", "b"])
        store.move(in: .places, from: [0], to: 2)
        #expect(sandbox.store().items(in: .places).map(\.text) == ["b", "a"])
        #expect(sandbox.store().items(in: .coping).map(\.text) == ["3", "1", "2"])
    }

    @Test func editorSavesASection() {
        let store = sandbox.store()
        store.add("Music", to: .coping)
        store.add("Park", to: .places)
        var items = store.items(in: .coping)
        items[0].text = "Loud music"
        items += [PlanItem(section: .coping, text: " "), PlanItem(section: .coping, text: "Walk")]
        store.setItems(items, in: .coping)
        let again = sandbox.store()
        #expect(again.items(in: .coping).map(\.text) == ["Loud music", "Walk"])
        #expect(again.items(in: .coping).first?.id == items[0].id)
        #expect(again.items(in: .places).map(\.text) == ["Park"])
    }

    @Test func noLimitOnEntries() {
        let store = sandbox.store()
        store.setItems((0..<500).map { PlanItem(section: .coping, text: "Item \($0)") }, in: .coping)
        #expect(sandbox.store().items(in: .coping).count == 500)
    }

    // MARK: Damage

    /// Cut the file off at many places. The backup always takes over, and the damaged file is kept.
    @Test func recoversFromADamagedFile() throws {
        let store = sandbox.store()
        store.add("One", to: .coping)
        store.add("Two", to: .coping)
        let whole = try Data(contentsOf: planURL), backup = try Data(contentsOf: backupURL)
        for length in stride(from: 0, to: whole.count - 2, by: 7) {
            try? FileManager.default.removeItem(at: sandbox.plan)
            try FileManager.default.createDirectory(at: sandbox.plan, withIntermediateDirectories: true)
            try whole.prefix(length).write(to: planURL)
            try backup.write(to: backupURL)
            let again = sandbox.store()
            #expect(again.items(in: .coping).map(\.text) == ["One"])
            guard case .backupUsed(let date) = again.notice else { Issue.record("No notice at \(length)"); return }
            #expect(date != nil)
            #expect(sandbox.files(in: sandbox.plan).contains { $0.hasPrefix("damaged-") })
            // From the next launch on it is an ordinary plan.
            #expect(sandbox.store().notice == nil)
            #expect(sandbox.store().plan.words == [Words(.coping, "One")])
        }
    }

    @Test func recoversFromAMissingFile() throws {
        let store = sandbox.store()
        store.add("One", to: .coping)
        store.add("Two", to: .coping)
        try FileManager.default.removeItem(at: planURL)
        #expect(sandbox.store().items(in: .coping).map(\.text) == ["One"])
    }

    @Test func bothDamagedKeepsTheFilesAndSaysSo() throws {
        let store = sandbox.store()
        store.add("One", to: .coping)
        store.add("Two", to: .coping)
        try Data("x".utf8).write(to: planURL)
        try Data("y".utf8).write(to: backupURL)
        let again = sandbox.store()
        #expect(again.notice == .lost && again.phase == .ready && again.hadPlan)
        #expect(sandbox.files(in: sandbox.plan).filter { $0.hasPrefix("damaged-") }.count == 2)
        #expect(sandbox.store().notice == .lost, "Said again until there is a plan")
        again.add("New", to: .coping)
        #expect(sandbox.store().notice == nil)
        #expect(sandbox.files(in: sandbox.plan).filter { $0.hasPrefix("damaged-") }.count == 2)
    }

    /// Before the first unlock the file is there but can't be read. Nothing may be written over it.
    @Test func leavesAnUnreadableFileAlone() throws {
        sandbox.store().add("One", to: .coping)
        let before = try Data(contentsOf: planURL)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: planURL.path)
        let store = sandbox.store()
        #expect(store.phase == .notNow)
        #expect(store.add("Two", to: .coping) == nil)
        #expect(throws: (any Error).self) { try store.replace(with: Plan()) }
        #expect(sandbox.files(in: sandbox.plan) == ["plan.json"])

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: planURL.path)
        #expect(try Data(contentsOf: planURL) == before)
        store.load()
        #expect(store.phase == .ready && store.items(in: .coping).map(\.text) == ["One"])
    }

    // MARK: Full disk, or killed while saving

    @Test func fullDiskKeepsTheOldFileAndTheNewWords() {
        let disk = FakeDisk()
        let store = sandbox.store(disk.file)
        store.add("One", to: .coping)
        disk.isFull = true
        store.add("Two", to: .coping)
        #expect(store.hasUnsavedChanges)
        #expect(store.items(in: .coping).map(\.text) == ["One", "Two"], "Still on screen")
        #expect(sandbox.store().items(in: .coping).map(\.text) == ["One"], "The old file is whole")
        #expect(!store.retrySave())
        disk.isFull = false
        #expect(store.retrySave() && !store.hasUnsavedChanges)
        #expect(sandbox.store().items(in: .coping).map(\.text) == ["One", "Two"])
    }

    /// Stops the app at each of the writes in a save. The plan is always the old one or the new one.
    @Test(arguments: 0...2) func killedWhileSaving(at write: Int) {
        sandbox.store().add("One", to: .coping)
        let disk = FakeDisk()
        let store = sandbox.store(disk.file)
        disk.fail(after: write)
        store.add("Two", to: .coping)
        #expect([["One"], ["One", "Two"]].contains(sandbox.store().items(in: .coping).map(\.text)))
        #expect(sandbox.store().notice == nil)
    }

    @Test func aDamagedBackupIsNotWrittenOver() throws {
        let store = sandbox.store(), damaged = Data("damaged, but perhaps not beyond repair".utf8)
        store.add("One", to: .coping)
        try damaged.write(to: store.folder.backupURL)
        store.add("Two", to: .coping)
        let kept = sandbox.files(in: sandbox.plan).filter { $0.hasPrefix("damaged-") }
        #expect(try kept.map { try Data(contentsOf: sandbox.plan.appending(path: $0)) } == [damaged])
        // The backup is of use again.
        try FileManager.default.removeItem(at: store.folder.planURL)
        #expect(sandbox.store().items(in: .coping).map(\.text) == ["One"])
    }

    @Test func aDamagedPlanThatCannotBeMovedIsNotWrittenOver() throws {
        let store = sandbox.store(), damaged = Data("damaged, but perhaps not beyond repair".utf8)
        store.add("One", to: .coping)
        store.add("Two", to: .coping)
        try damaged.write(to: store.folder.planURL)
        // Files can still be written in the folder, but this one can't be moved.
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: store.folder.planURL.path)
        let later = sandbox.store()
        later.add("Three", to: .coping)
        #expect(try Data(contentsOf: store.folder.planURL) == damaged)
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: store.folder.planURL.path)
        later.load()
        #expect(later.items(in: .coping).map(\.text) == ["One"])
        #expect(sandbox.files(in: sandbox.plan).contains { $0.hasPrefix("damaged-") })
    }

    // MARK: Replace and bring back

    @Test func replacesAndBringsBack() throws {
        let store = sandbox.store()
        store.add("Old", to: .coping)
        store.setOther("Old notes")
        let old = store.plan
        #expect(store.replacedPlans.isEmpty)
        try store.replace(with: Plan(items: [PlanItem(section: .places, text: "New")]))
        #expect(sandbox.store().plan.words == [Words(.places, "New")])
        #expect(sandbox.store().plan.other == "")

        // At a later launch, and back again.
        let later = sandbox.store()
        #expect(later.replacedPlans.map(\.plan.words) == [old.words])
        try later.restore(try #require(later.replacedPlans.first))
        #expect(sandbox.store().plan.hasSameContent(as: old))
        #expect(later.replacedPlans.map(\.plan.words) == [[Words(.places, "New")]])
        try later.restore(try #require(later.replacedPlans.first))
        #expect(sandbox.store().plan.words == [Words(.places, "New")])
    }

    @Test func replacingTwiceKeepsBothOldPlans() throws {
        let store = sandbox.store()
        store.add("First", to: .coping)
        try store.replace(with: Plan(items: [PlanItem(section: .coping, text: "Second")]))
        try store.replace(with: Plan(items: [PlanItem(section: .coping, text: "Third")]))
        #expect(sandbox.files(in: sandbox.plan).filter { $0.hasPrefix("replaced-") }.count == 2)
        let later = sandbox.store()
        #expect(later.replacedPlans.map(\.plan.words) == [[Words(.coping, "Second")], [Words(.coping, "First")]])
        #expect(later.replacedPlans.allSatisfy { abs($0.date.timeIntervalSinceNow) < 60 })
        // The person's own plan, the oldest.
        try later.restore(try #require(later.replacedPlans.last))
        #expect(sandbox.store().plan.words == [Words(.coping, "First")])
        #expect(sandbox.store().replacedPlans.map(\.plan.words) == [[Words(.coping, "Third")], [Words(.coping, "Second")]])
    }

    @Test func bringingPlansBackAndForthOffersEachOnce() throws {
        let store = sandbox.store()
        store.add("Original", to: .coping)
        for text in ["Imported", "Imported again"] { try store.replace(with: Plan(items: [PlanItem(section: .coping, text: text)])) }
        for _ in 0..<3 { try store.restore(try #require(store.replacedPlans.first)) }
        #expect(store.replacedPlans.count == 2)
        #expect(Set((store.replacedPlans.map(\.plan) + [store.plan]).flatMap(\.items).map(\.text)) == ["Original", "Imported", "Imported again"])
    }

    @Test(arguments: 0...2) func replacingOnAFullDiskChangesNothing(at write: Int) {
        let disk = FakeDisk()
        let store = sandbox.store(disk.file)
        store.add("Old", to: .coping)
        disk.fail(after: write)
        #expect(throws: (any Error).self) { try store.replace(with: Plan(items: [PlanItem(section: .coping, text: "New")])) }
        #expect(store.items(in: .coping).map(\.text) == ["Old"] && !store.hasUnsavedChanges && store.replacedPlans.isEmpty)
        #expect(sandbox.store().items(in: .coping).map(\.text) == ["Old"])
    }

    @Test func addingAFile() throws {
        let store = sandbox.store()
        store.add("Walk around the block", to: .coping)
        let result = store.add(try PlanFile.decode(Fixtures.data("plans/full.safetyplan")))
        #expect(result.added.count == 7)
        #expect(sandbox.store().plan.items.count == 8)
        #expect(store.add(try PlanFile.decode(Fixtures.data("plans/full.safetyplan"))).added.isEmpty)
    }

    // MARK: Drafts

    @Test func draftsSurviveAndStayOutOfThePlan() throws {
        let drafts = DraftStore(folder: sandbox.plan)
        let draft = Draft(items: [PlanItem(section: .coping, text: "Half a wo"), PlanItem(section: .coping, text: "")], text: "x")
        drafts[.section(.coping)] = draft
        drafts[.setup(.coping)] = Draft(text: "Setup")
        #expect(DraftStore(folder: sandbox.plan)[.section(.coping)] == draft)
        #expect(sandbox.store().plan.isEmpty && !sandbox.store().hadPlan)
        drafts[.section(.coping)] = nil
        #expect(DraftStore(folder: sandbox.plan)[.section(.coping)] == nil)
        #expect(DraftStore(folder: sandbox.plan)[.setup(.coping)] == Draft(text: "Setup"))
    }

    @Test func damagedDraftsDoNoHarm() throws {
        sandbox.store().add("One", to: .coping)
        try Data("{".utf8).write(to: sandbox.plan.appending(path: "drafts.json"))
        let drafts = DraftStore(folder: sandbox.plan)
        #expect(drafts[.other] == nil)
        drafts[.other] = Draft(text: "y")
        #expect(DraftStore(folder: sandbox.plan)[.other]?.text == "y")
        #expect(sandbox.store().items(in: .coping).count == 1)
    }
}
