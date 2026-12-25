import Foundation
import Observation
import SwiftUI

/// The person's plan. Every change is saved at once. The screens read `plan` and call the methods here.
@Observable
final class PlanStore {
    enum Phase: Sendable {
        case notLoaded
        case ready
        /// The plan is there but can't be opened right now (the phone hasn't been unlocked since it started).
        /// Changes are refused, so nothing can be overwritten. `load()` again when the app comes forward.
        case notNow
    }

    /// Something to tell the person once.
    enum Notice: Equatable, Sendable {
        /// `problem.backupUsed`: the date is when the backup was saved.
        case backupUsed(Date?)
        /// `problem.planTitle`: neither the plan nor its backup could be read. The files are kept.
        case lost
    }

    private(set) var plan = Plan()
    private(set) var phase = Phase.notLoaded
    var notice: Notice?
    /// The last change is on screen but not on the disk (`problem.saveTitle`). `retrySave()` tries again.
    private(set) var hasUnsavedChanges = false
    private var replaced: [PlanFolder.Replaced] = []

    /// The plans that "Replace" put away and that differ from the current one and from each other, newest first. All of
    /// them: after a second import the person's own is no longer the newest.
    var replacedPlans: [PlanFolder.Replaced] {
        replaced.reduce(into: []) { kept, old in
            if !old.plan.hasSameContent(as: plan), !kept.contains(where: { $0.plan.hasSameContent(as: old.plan) }) { kept.append(old) }
        }
    }

    @ObservationIgnored let folder: PlanFolder
    @ObservationIgnored private let now: () -> Date

    init(folder: PlanFolder = PlanFolder(url: PlanFolder.standardURL), now: @escaping () -> Date = { Date() }) {
        self.folder = folder
        self.now = now
    }

    /// Whether a plan was ever saved by this version, even one that can't be read now.
    private(set) var hadPlan = false

    func load() {
        guard phase != .ready else { return }
        switch folder.load() {
        case .nothing:
            phase = .ready
        case .plan(let loaded):
            (plan, phase, hadPlan) = (loaded, .ready, true)
        case .backup(let loaded):
            (plan, phase, hadPlan) = (loaded, .ready, true)
            notice = .backupUsed(loaded.updated)
        case .lost:
            (phase, hadPlan) = (.ready, true)
            notice = .lost
        case .notNow:
            phase = .notNow
        }
        replaced = folder.replaced()
    }

    func items(in section: PlanSection) -> [PlanItem] { plan.items(in: section) }

    /// Contacts with a number, for Crisis.
    var contactsWithNumber: [PlanItem] { items(in: .contacts).filter { !PlanText.isBlank($0.phone ?? "") } }

    // MARK: Changes

    /// Adds an entry at the end of its section. Nothing written adds nothing.
    @discardableResult
    func add(_ text: String, phone: String? = nil, to section: PlanSection) -> PlanItem? {
        guard let item = Self.clean(PlanItem(section: section, text: text, phone: phone)) else { return nil }
        return change { $0.items.append(item) } ? item : nil
    }

    /// Changes an entry. Clearing everything in it removes it.
    func update(_ id: PlanItem.ID, text: String, phone: String? = nil) {
        change { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }) else { return }
            var item = plan.items[index]
            (item.text, item.phone) = (text, phone)
            if let item = Self.clean(item) { plan.items[index] = item } else { plan.items.remove(at: index) }
        }
    }

    func delete(_ id: PlanItem.ID) {
        change { $0.items.removeAll { $0.id == id } }
    }

    /// Moves entries inside a section. The offsets are the ones SwiftUI's `onMove` gives.
    func move(in section: PlanSection, from offsets: IndexSet, to destination: Int) {
        var items = items(in: section)
        items.move(fromOffsets: offsets, toOffset: destination)
        setItems(items, in: section)
    }

    /// Replaces a whole section, for an editor with Cancel and Save. Blank entries are left out. Ids stay.
    func setItems(_ items: [PlanItem], in section: PlanSection) {
        change { plan in
            // Other sections keep their places; this section's entries go where its first one was.
            let start = plan.items.firstIndex { $0.section == section } ?? plan.items.endIndex
            plan.items.removeAll { $0.section == section }
            let new = items.compactMap { item in
                Self.clean(PlanItem(id: item.id, section: section, text: item.text, phone: item.phone))
            }
            plan.items.insert(contentsOf: new, at: min(start, plan.items.endIndex))
        }
    }

    func setOther(_ text: String) {
        change { $0.other = PlanText.isBlank(text) ? "" : text }
    }

    /// For text that was `base` when the writing began. What came into the plan since then is kept.
    func setOther(_ text: String, since base: String) { setOther(PlanMerge.edited(text, from: base, now: plan.other)) }

    /// Tries again after `hasUnsavedChanges`.
    @discardableResult
    func retrySave() -> Bool { hasUnsavedChanges ? save() : true }

    // MARK: Whole plans

    /// Adds what isn't there yet. Returns how many entries were added.
    @discardableResult
    func add(_ incoming: Plan) -> PlanMerge.Result {
        let result = PlanMerge.add(incoming, to: plan)
        change { $0 = result.plan }
        return result
    }

    /// Swaps in another plan. The old one is put away first; if that fails, nothing changes and it throws.
    func replace(with new: Plan) throws {
        guard phase == .ready else { throw PlanFileProblem.unreadable }
        let old = plan, wasUnsaved = hasUnsavedChanges
        let kept = old.isEmpty ? nil : try folder.keepReplaced(old)
        change { $0.items = new.items; $0.other = new.other }
        guard !hasUnsavedChanges else {
            (plan, hasUnsavedChanges) = (old, wasUnsaved)
            if let kept { try? FileManager.default.removeItem(at: kept) }
            throw CocoaError(.fileWriteUnknown)
        }
        replaced = folder.replaced()
    }

    /// Brings a replaced plan back, and puts the current one away in its place.
    func restore(_ old: PlanFolder.Replaced) throws {
        try replace(with: old.plan)
        // Its words are in plan.json now.
        try? FileManager.default.removeItem(at: old.url)
        replaced = folder.replaced()
    }

    /// Makes a change and saves it. Returns false if the change was refused. A change that can't be saved
    /// stays on screen and sets `hasUnsavedChanges`.
    @discardableResult
    private func change(_ edit: (inout Plan) -> Void) -> Bool {
        guard phase == .ready else { return false }
        var changed = plan
        edit(&changed)
        guard !changed.hasSameContent(as: plan) || hasUnsavedChanges else { return true }
        changed.updated = now()
        plan = changed
        save()
        return true
    }

    @discardableResult
    private func save() -> Bool {
        do {
            try folder.save(plan)
            hasUnsavedChanges = false
            hadPlan = true
        } catch {
            hasUnsavedChanges = true
        }
        return !hasUnsavedChanges
    }

    private static func clean(_ item: PlanItem) -> PlanItem? {
        var item = item
        item.text = PlanText.trimmed(item.text)
        item.phone = item.phone.map(PlanText.trimmed).flatMap { $0.isEmpty ? nil : $0 }
        return item.isBlank ? nil : item
    }
}
