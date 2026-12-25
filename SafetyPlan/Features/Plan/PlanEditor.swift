import Foundation
import Observation

/// One section while it is being changed. Nothing reaches the plan before `save()`. What is typed is kept as a
/// draft as well, so a phone call or a closed app loses nothing. `save()` and `cancel()` remove the draft.
@Observable
final class PlanEditor {
    let part: PlanPart
    /// The entries, blank ones included.
    var items: [PlanItem] = [] { didSet { if items != oldValue { keepDraftSoon() } } }
    /// The free text of Other.
    var text = "" { didSet { if text != oldValue { keepDraftSoon() } } }
    /// Opened with changes from an earlier time (`editor.draftRestored`).
    private(set) var hasRestoredDraft = false

    @ObservationIgnored private let store: PlanStore
    @ObservationIgnored private let drafts: DraftStore
    @ObservationIgnored private let originalItems: [PlanItem]
    @ObservationIgnored private let originalText: String
    /// See `Draft.baseIDs`.
    @ObservationIgnored private var baseIDs: Set<String>
    @ObservationIgnored private var baseText: String
    /// Return leaves the cursor in the same field and puts the finished entry in a row above it. The entry takes
    /// its id in the plan along, so from then on the ids in `items` name rows on the screen.
    private var planIDs: [PlanItem.ID: PlanItem.ID] = [:]
    @ObservationIgnored private var pendingDraft: Task<Void, Never>?
    @ObservationIgnored private var isFinished = false
    @ObservationIgnored private var hasTriedToSave = false

    init(part: PlanPart, store: PlanStore, drafts: DraftStore) {
        (self.part, self.store, self.drafts) = (part, store, drafts)
        if case .section(let section) = part { originalItems = store.items(in: section) } else { originalItems = [] }
        originalText = store.plan.other
        baseIDs = Set(originalItems.map(\.id))
        baseText = originalText
        items = originalItems
        text = originalText
        if let draft = drafts[part.draftKey] {
            items = draft.items
            text = draft.text
            if let ids = draft.baseIDs { baseIDs = Set(ids) }
            if let base = draft.baseText { baseText = base }
            takeInNews()
            hasRestoredDraft = hasChanges
        }
    }

    private var section: PlanSection? {
        if case .section(let section) = part { section } else { nil }
    }

    var hasChanges: Bool {
        section == nil ? PlanText.trimmed(text) != PlanText.trimmed(originalText) : Self.words(entries) != Self.words(originalItems)
    }

    /// The entries under the ids they have in the plan. See `planIDs`.
    private var entries: [PlanItem] {
        items.map { item in
            var item = item
            item.id = planIDs[item.id] ?? item.id
            return item
        }
    }

    private static func words(_ items: [PlanItem]) -> [[String]] {
        items.filter { !$0.isBlank }.map { [$0.id, PlanText.trimmed($0.text), PlanText.trimmed($0.phone ?? "")] }
    }

    // MARK: Entries

    /// Adds an empty entry to write in, or finds the empty one that is already there. Returns its id.
    @discardableResult
    func addBlank() -> PlanItem.ID {
        if let blank = items.first(where: \.isBlank) { return blank.id }
        return insert("")
    }

    /// Adds an example or a chosen contact, in the empty entry if there is one.
    func add(_ text: String, phone: String? = nil) {
        if let blank = items.firstIndex(where: \.isBlank) {
            (items[blank].text, items[blank].phone) = (text, phone)
        } else {
            insert(text, phone: phone)
        }
    }

    @discardableResult
    private func insert(_ text: String, phone: String? = nil) -> PlanItem.ID {
        let item = PlanItem(section: section ?? .warningSigns, text: text, phone: phone)
        items.append(item)
        return item.id
    }

    /// By id, not by place: after Return the entry is one row further down, before the screen has caught up.
    subscript(text id: PlanItem.ID) -> String {
        get { items.first { $0.id == id }?.text ?? "" }
        set { if let index = items.firstIndex(where: { $0.id == id }) { items[index].text = newValue } }
    }

    subscript(phone id: PlanItem.ID) -> String {
        get { items.first { $0.id == id }?.phone ?? "" }
        set { if let index = items.firstIndex(where: { $0.id == id }) { items[index].phone = newValue.isEmpty ? nil : newValue } }
    }

    /// Return: what comes before the cursor moves to a row above, and the rest stays in the field, which keeps the
    /// cursor. So nothing typed meanwhile is lost. False in an empty entry: the writing is done.
    func split(_ id: PlanItem.ID, _ done: String, _ rest: String) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return true }
        var list = items
        let field = list[index].id
        list[index].text = rest
        if !PlanText.isBlank(done) {
            var entry = PlanItem(section: section ?? .warningSigns, text: done)
            planIDs[entry.id] = planIDs[field] ?? field
            planIDs[field] = UUID().uuidString
            swap(&entry.phone, &list[index].phone)
            list.insert(entry, at: index)
            // One empty entry is enough.
            if PlanText.isBlank(rest) { list.removeAll { $0.isBlank && $0.id != field } }
        }
        items = list
        return !(PlanText.isBlank(done) && PlanText.isBlank(rest))
    }

    /// Delete in an empty entry: the empty entry goes away and the cursor is at the end of the one before. As with
    /// Return the field stays, and takes over the words and the place of that entry. Nil if there is none.
    func joinPrevious(_ id: PlanItem.ID) -> String? {
        guard let index = items.firstIndex(where: { $0.id == id }), index > 0, items[index].text.isEmpty else { return nil }
        var list = items
        let previous = list.remove(at: index - 1)
        planIDs[id] = planIDs[previous.id] ?? previous.id
        list[index - 1].text = previous.text
        items = list
        return previous.text
    }

    func remove(_ id: PlanItem.ID) { items.removeAll { $0.id == id } }

    /// By dragging: the offsets are the ones SwiftUI's `onMove` gives.
    func move(from offsets: IndexSet, to destination: Int) {
        let moving = offsets.sorted().map { items[$0] }
        var rest = items
        for index in offsets.sorted(by: >) { rest.remove(at: index) }
        rest.insert(contentsOf: moving, at: destination - offsets.count { $0 < destination })
        items = rest
    }

    func canMove(_ id: PlanItem.ID, by step: Int) -> Bool {
        items.firstIndex { $0.id == id }.map { items.indices.contains($0 + step) } ?? false
    }

    /// With VoiceOver: one place up (-1) or down (1).
    func move(_ id: PlanItem.ID, by step: Int) {
        guard canMove(id, by: step), let index = items.firstIndex(where: { $0.id == id }) else { return }
        items.swapAt(index, index + step)
    }

    /// The examples that aren't in the list yet.
    var examples: [String] {
        let used = Set(items.map { PlanText.key($0.text) })
        return part.examples.filter { !used.contains(PlanText.key($0)) }
    }

    // MARK: Leaving

    /// Saves the section. False when it could not be written: stay open, say so, and keep the words.
    func save() -> Bool {
        hasTriedToSave = true
        takeInNews()
        if let section {
            store.setItems(entries, in: section)
            baseIDs = Set(store.items(in: section).map(\.id))
        } else {
            store.setOther(text)
            baseText = store.plan.other
        }
        if store.hasUnsavedChanges {
            keepDraft()
            return false
        }
        finish()
        return true
    }

    /// Adds what came into the plan since the editing began, such as an imported file.
    private func takeInNews() {
        if let section {
            let here = Set(entries.map(\.id)), current = store.items(in: section)
            items += current.filter { !baseIDs.contains($0.id) && !here.contains($0.id) }
            baseIDs.formUnion(current.map(\.id))
        } else if store.plan.other != baseText {
            text = PlanMerge.edited(text, from: baseText, now: store.plan.other)
            baseText = store.plan.other
        }
    }

    /// Leaves the plan as it was before.
    func cancel() {
        if hasTriedToSave {
            if let section { store.setItems(originalItems, in: section) } else { store.setOther(originalText) }
        }
        finish()
    }

    private func finish() {
        isFinished = true
        pendingDraft?.cancel()
        drafts[part.draftKey] = nil
    }

    /// Writes the draft now. Call when the app goes to the background and when the editor goes away.
    func keepDraft() {
        pendingDraft?.cancel()
        guard !isFinished else { return }
        drafts[part.draftKey] = hasChanges
            ? Draft(items: entries, text: section == nil ? text : "", baseIDs: baseIDs.sorted(), baseText: section == nil ? baseText : nil)
            : nil
    }

    /// Not at every key: each time writes a file.
    private func keepDraftSoon() {
        pendingDraft?.cancel()
        pendingDraft = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.keepDraft() }
        }
    }
}
