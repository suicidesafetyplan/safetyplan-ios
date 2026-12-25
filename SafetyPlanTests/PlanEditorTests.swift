import Foundation
import Testing
@testable import SafetyPlan

struct PlanEditorTests {
    let sandbox: Sandbox
    let store: PlanStore
    let drafts: DraftStore

    init() throws {
        sandbox = try Sandbox()
        store = sandbox.store()
        drafts = DraftStore(folder: sandbox.plan)
        for text in ["Walk", "Music", "Tea"] { store.add(text, to: .coping) }
        store.add("Park", to: .places)
        store.setOther("Notes")
    }

    private func editor(_ part: PlanPart = .section(.coping)) -> PlanEditor { PlanEditor(part: part, store: store, drafts: drafts) }
    private var saved: [String] { sandbox.store().items(in: .coping).map(\.text) }

    @Test func savesOnlyWhenAsked() {
        let editor = editor()
        #expect(!editor.hasChanges)
        editor.items[0].text = "Walk far"
        editor.remove(editor.items[1].id)
        editor.add("Draw")
        editor.addBlank()
        #expect(editor.hasChanges && saved == ["Walk", "Music", "Tea"])
        #expect(editor.save())
        #expect(saved == ["Walk far", "Tea", "Draw"])
        #expect(sandbox.store().items(in: .places).map(\.text) == ["Park"])
        #expect(drafts[.section(.coping)] == nil)
    }

    @Test func emptyEntriesAreNotChanges() {
        let editor = editor()
        editor.addBlank()
        editor.items[0].text += "  "
        #expect(!editor.hasChanges)
    }

    @Test func savesAnEmptySection() {
        let editor = editor()
        for item in editor.items { editor.remove(item.id) }
        #expect(editor.hasChanges && editor.save() && saved == [])
    }

    @Test func movesByDragAndByStep() {
        let editor = editor()
        editor.move(from: [0], to: 3)
        #expect(editor.items.map(\.text) == ["Music", "Tea", "Walk"])
        editor.move(from: [2], to: 0)
        #expect(editor.items.map(\.text) == ["Walk", "Music", "Tea"])
        let tea = editor.items[2].id
        #expect(editor.canMove(tea, by: -1) && !editor.canMove(tea, by: 1))
        editor.move(tea, by: -1)
        editor.move(tea, by: -1)
        editor.move(tea, by: -1)
        #expect(editor.items.map(\.text) == ["Tea", "Walk", "Music"])
        #expect(editor.save() && saved == ["Tea", "Walk", "Music"])
    }

    @Test func examplesFillTheEmptyEntryAndLeaveTheList() throws {
        let editor = editor()
        #expect(editor.examples.count == 4)
        let blank = editor.addBlank()
        #expect(editor.addBlank() == blank)
        let example = try #require(editor.examples.first)
        editor.add(example)
        #expect(editor.items.count == 4 && editor.items.last?.id == blank && editor.items.last?.text == example)
        #expect(editor.examples.count == 3 && !editor.examples.contains(example))
        #expect(PlanPart.section(.contacts).examples.isEmpty && PlanPart.other.examples.isEmpty)
    }

    @Test func returnStartsTheNextEntryInTheSameField() throws {
        let editor = editor()
        let field = editor.items[0].id, blank = editor.addBlank()
        #expect(editor.split(field, "Walk", ""))
        // The field is empty now, below the finished entry. The other empty one is gone.
        #expect(editor.items.map(\.text) == ["Walk", "", "Music", "Tea"] && editor.items[1].id == field)
        #expect(!editor.items.contains { $0.id == blank } && !editor.hasChanges)
        editor[text: field] = "Run"
        #expect(editor.items.map(\.text) == ["Walk", "Run", "Music", "Tea"] && editor.split(field, "Run", ""))
        #expect(editor.items.map(\.text) == ["Walk", "Run", "", "Music", "Tea"] && editor.items[2].id == field)
        // In the middle of an entry, and at its start, where there is nothing to move.
        #expect(editor.split(field, "Sw", "im") && editor.split(field, "", "im"))
        #expect(editor.items.map(\.text) == ["Walk", "Run", "Sw", "im", "Music", "Tea"])
        // In an empty entry, Return is the end.
        #expect(editor.split(field, "im", "") && !editor.split(field, "", " "))
        #expect(editor.save() && saved == ["Walk", "Run", "Sw", "im", "Music", "Tea"])
    }

    /// The entry above the field is the old one, so a draft, an import and the plan still know it by its id.
    @Test func returnKeepsTheEntrysID() {
        let ids = store.items(in: .coping).map(\.id)
        let editor = editor(), field = editor.items[0].id
        #expect(editor.split(field, "Walk", ""))
        editor.items[1].text = "Run"
        editor.keepDraft()
        let again = self.editor()
        #expect(again.items.map(\.text) == ["Walk", "Run", "Music", "Tea"] && again.items[0].id == ids[0] && again.items[2].id == ids[1])
        #expect(again.save())
        let now = store.items(in: .coping).map(\.id)
        #expect(now.count == 4 && Set(now).count == 4 && [now[0], now[2], now[3]] == ids)
    }

    // MARK: Drafts

    /// Delete in an empty entry goes back to the one before, which stays the same entry in the plan.
    @Test func deleteInAnEmptyEntryGoesBack() {
        let editor = editor(), music = editor.items[1].id
        #expect(editor.split(music, "Music", ""))
        #expect(editor.items.map(\.text) == ["Walk", "Music", "", "Tea"])
        #expect(editor.joinPrevious(editor.items[2].id) == "Music")
        #expect(editor.items.map(\.text) == ["Walk", "Music", "Tea"] && !editor.hasChanges)
        #expect(editor.joinPrevious(editor.items[1].id) == nil, "Not empty")
        editor[text: editor.items[0].id] = ""
        #expect(editor.joinPrevious(editor.items[0].id) == nil, "Nothing before it")
        #expect(editor.save() && saved == ["Music", "Tea"])
    }

    /// A field can write once more after its contact was removed or moved. It never writes into someone else's.
    @Test func contactFieldsFindTheirOwnContact() {
        store.add("Sam", phone: "1", to: .contacts)
        store.add("Dana", phone: "2", to: .contacts)
        let editor = editor(.section(.contacts)), sam = editor.items[0].id, dana = editor.items[1].id
        editor.remove(sam)
        editor[phone: sam] = "9"
        editor[phone: dana] = "3"
        #expect(editor.items.map(\.phone) == ["3"] && editor[phone: sam].isEmpty)
        editor[phone: dana] = ""
        #expect(editor.items[0].phone == nil)
    }

    @Test func draftOutlivesTheApp() {
        let first = editor()
        first.items[0].text = "Walk far"
        first.addBlank()
        first.keepDraft()

        let again = PlanEditor(part: .section(.coping), store: sandbox.store(), drafts: DraftStore(folder: sandbox.plan))
        #expect(again.hasRestoredDraft && again.items.map(\.text) == ["Walk far", "Music", "Tea", ""])
        #expect(saved == ["Walk", "Music", "Tea"])
        again.cancel()
        again.keepDraft()
        #expect(DraftStore(folder: sandbox.plan)[.section(.coping)] == nil)
        #expect(saved == ["Walk", "Music", "Tea"])
    }

    @Test func typingKeepsADraftByItself() async throws {
        let editor = editor(.other)
        editor.text = "Notes and more"
        try await Task.sleep(for: .milliseconds(900))
        #expect(DraftStore(folder: sandbox.plan)[.other]?.text == "Notes and more")
        editor.text = "Notes"
        editor.keepDraft()
        #expect(drafts[.other] == nil)
    }

    /// An import while a draft waits. Saving the draft must not drop what came in.
    @Test func draftKeepsWhatWasImportedMeanwhile() {
        let first = editor(), notes = editor(.other)
        first.remove(first.items[0].id)
        first.keepDraft()
        notes.text = "My notes"
        notes.keepDraft()
        store.add(Plan(items: [PlanItem(section: .coping, text: "Imported")], other: "Imported notes"))

        let again = editor()
        #expect(again.items.map(\.text) == ["Music", "Tea", "Imported"])
        again.remove(again.items[2].id)
        #expect(again.save() && saved == ["Music", "Tea"])

        let notesAgain = editor(.other)
        #expect(notesAgain.text == "My notes\n\nImported notes" && notesAgain.save())
        #expect(sandbox.store().plan.other == "My notes\n\nImported notes")
    }

    // MARK: A full disk

    @Test func failedSaveKeepsTheWords() throws {
        let disk = FakeDisk(), store = sandbox.store(disk.file)
        let editor = PlanEditor(part: .section(.coping), store: store, drafts: drafts)
        editor.add("Draw")
        disk.isFull = true
        #expect(!editor.save())
        #expect(editor.items.last?.text == "Draw" && drafts[.section(.coping)]?.items.last?.text == "Draw")
        #expect(saved == ["Walk", "Music", "Tea"])
        disk.isFull = false
        #expect(editor.save() && !store.hasUnsavedChanges && drafts[.section(.coping)] == nil)
        #expect(saved == ["Walk", "Music", "Tea", "Draw"])
    }

    @Test func cancelAfterAFailedSaveUndoesIt() {
        let disk = FakeDisk(), store = sandbox.store(disk.file)
        let editor = PlanEditor(part: .other, store: store, drafts: drafts)
        editor.text = "Other words"
        disk.isFull = true
        #expect(!editor.save())
        editor.cancel()
        #expect(store.plan.other == "Notes")
        disk.isFull = false
        store.retrySave()
        #expect(sandbox.store().plan.other == "Notes" && drafts[.other] == nil)
    }

    // MARK: Text

    @Test func everySectionHasItsText() {
        #expect(PlanPart.allCases.map(\.name) == ["warningSigns", "coping", "reasonsToLive", "contacts", "places", "environment", "other"])
        for part in PlanPart.allCases {
            #expect(!part.title.hasPrefix("section.") && !part.question.hasPrefix("section."))
            #expect(part.examples.allSatisfy { !$0.hasPrefix("example.") })
        }
        #expect(localized("import.added", 1) == "1 entry added" && localized("import.added", 3) == "3 entries added")
        #expect(localized("contact.call", "100% Sam") == "Call 100% Sam")
    }

    @Test(arguments: [("Biscuit, my dog 🐕", true), ("Прогулка", true), ("Περπάτημα", true), ("Đi bộ", true), ("555-0112", true),
                      ("المشي", false), ("散歩", false), ("เดินเล่น", false), ("Tea 茶", false), ("", true)])
    func serifOnlyWhereItHasTheLetters(text: String, hasSerif: Bool) { #expect(OwnWords.hasSerif(text) == hasSerif) }
}
