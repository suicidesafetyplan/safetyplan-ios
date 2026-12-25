import Foundation
import Observation

/// Bringing in a plan file, step by step. Nothing changes until the person says so. `importDialogs` shows it.
@Observable
final class PlanImport {
    enum Step: Equatable {
        /// The file is fine and there is no plan yet.
        case confirm(Plan)
        /// There is a plan already: add to it, or replace it?
        case choose(Plan)
        case confirmRestore(PlanFolder.Replaced)
        /// More than one plan was replaced. Which one?
        case chooseRestore([PlanFolder.Replaced])
        case message(title: String, text: String = "")
    }

    var step: Step?

    @ObservationIgnored private let store: PlanStore
    @ObservationIgnored private let drafts: DraftStore

    init(store: PlanStore, drafts: DraftStore) { (self.store, self.drafts) = (store, drafts) }

    /// Checks a file someone chose or opened, and asks what to do with it.
    func open(_ url: URL) {
        do {
            let plan = try PlanTransfer.read(url)
            if plan.isEmpty {
                step = .message(title: localized("import.badFileTitle"), text: localized("import.emptyFileText"))
            } else {
                step = store.plan.isEmpty && unsavedWords.isEmpty ? .confirm(plan) : .choose(plan)
            }
        } catch {
            step = .message(title: localized("import.badFileTitle"),
                            text: localized(error == .newerVersion ? "import.newerFileText" : "import.badFileText"))
        }
    }

    /// "The file has 12 entries." The free text counts as one.
    nonisolated static func count(_ plan: Plan) -> Int { plan.items.count + (PlanText.isBlank(plan.other) ? 0 : 1) }

    /// Into an empty plan.
    func take(_ plan: Plan) {
        store.add(plan)
        step = store.hasUnsavedChanges ? Self.couldNotSave : .message(title: localized("import.done"))
    }

    /// Adds what isn't in the plan yet.
    func add(_ plan: Plan) {
        let result = store.add(plan)
        if store.hasUnsavedChanges {
            step = Self.couldNotSave
        } else if result.added.isEmpty {
            step = .message(title: localized(result.otherChanged ? "import.done" : "import.nothingNew"))
        } else {
            step = .message(title: localized("import.added", result.added.count))
        }
    }

    /// Puts the file's plan in place of this one, which is kept and can be brought back.
    func replace(with plan: Plan) {
        swap("import.replaced") { try store.replace(with: plan) }
    }

    func askToRestore() {
        let plans = store.replacedPlans
        step = plans.count > 1 ? .chooseRestore(plans) : plans.first.map(Step.confirmRestore)
    }

    func restore(_ old: PlanFolder.Replaced) { swap("import.restored") { try store.restore(old) } }

    /// Unsaved changes belong to the plan that goes away. They are put away with it, so that no words are lost,
    /// and so that a draft can't write the old plan's section over the new one.
    private func swap(_ done: String, _ action: () throws -> Void) {
        let words = unsavedWords
        if !words.isEmpty { store.add(words) }
        do {
            try action()
            for part in PlanPart.allCases { drafts[part.draftKey] = nil }
            step = .message(title: localized(done))
        } catch {
            step = Self.couldNotSave
        }
    }

    private var unsavedWords: Plan {
        var plan = Plan()
        for part in PlanPart.allCases {
            guard let draft = drafts[part.draftKey] else { continue }
            if case .section = part { plan.items += draft.items.filter { !$0.isBlank } } else { plan.other = draft.text }
        }
        return plan
    }

    private static var couldNotSave: Step { .message(title: localized("problem.saveTitle"), text: localized("problem.saveText")) }
}
