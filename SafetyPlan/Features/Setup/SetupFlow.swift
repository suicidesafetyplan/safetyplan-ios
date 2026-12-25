import Foundation
import Observation

/// Setup, step by step: the first screen (0), one step for each section (1 to 7), and the last screen (8).
/// Nothing is required. What is added is in the plan at once. What is half typed is kept as a draft, and joins the
/// plan when the person leaves the step, or at the next launch.
@Observable
final class SetupFlow {
    static let last = PlanPart.allCases.count + 1

    private(set) var step: Int
    /// The last move was Back, so the steps slide the other way.
    private(set) var goesBack = false
    /// The entry being typed, a contact's name, or all of Other.
    var text = "" { didSet { if text != oldValue { keepDraftSoon() } } }
    var phone = "" { didSet { if phone != oldValue { keepDraftSoon() } } }
    /// The last change is not on the disk (`problem.saveTitle`).
    var couldNotSave = false

    @ObservationIgnored private let model: AppModel
    /// Other as it was in the plan when the typing began. An opened plan file can add to it meanwhile.
    @ObservationIgnored private var baseText = ""
    @ObservationIgnored private var pendingDraft: Task<Void, Never>?

    init(model: AppModel) {
        self.model = model
        step = switch model.settings.setup {
        case .inProgress(let step): step
        // From the row on Plan: no need to see the first screen again.
        case .skipped, .finished: 1
        case .notStarted: 0
        }
        readDraft()
    }

    /// Setup is on screen.
    func begin() { if part != nil { model.settings.setup = .inProgress(step: step) } }

    /// The step's section. Nil on the first and last screens.
    var part: PlanPart? { (1..<Self.last).contains(step) ? PlanPart.allCases[step - 1] : nil }

    var items: [PlanItem] { items(in: part) }

    /// A step that is sliding away still shows its own section.
    func items(in part: PlanPart?) -> [PlanItem] {
        if case .section(let section) = part { model.plan.items(in: section) } else { [] }
    }

    var hasTyped: Bool { !PlanText.isBlank(text) || !PlanText.isBlank(phone) }

    /// An entry or a contact is typed and not in the plan yet. Other has no Add: all of it is one text.
    var canAdd: Bool { part != .other && hasTyped }

    /// The examples that aren't in the plan yet.
    var examples: [String] { examples(for: part) }

    func examples(for part: PlanPart?) -> [String] {
        let used = Set(items(in: part).map { PlanText.key($0.text) })
        return part?.examples.filter { !used.contains(PlanText.key($0)) } ?? []
    }

    // MARK: Entries

    /// Puts what is typed into the plan.
    func commit() {
        // On the disk first: if the plan can't be saved, this is the only copy that outlives the app.
        if hasTyped { keepDraft() }
        pendingDraft?.cancel()
        switch part {
        case .section(let section):
            if hasTyped { change { $0.add(text, phone: section == .contacts ? phone : nil, to: section) } }
            (text, phone) = ("", "")
        case .other:
            if text != baseText { change { $0.setOther(text, since: baseText) } }
            baseText = model.plan.plan.other
            text = baseText
        case nil: return
        }
        pendingDraft?.cancel()
        if !model.plan.hasUnsavedChanges { draft = nil }
    }

    /// Return: what comes before the cursor is an entry, and the rest stays in the field. False when the field is
    /// empty: the writing is done.
    func split(_ done: String, _ rest: String) -> Bool {
        text = done
        let goesOn = hasTyped || !PlanText.isBlank(rest)
        commit()
        text = rest
        return goesOn
    }

    func add(_ text: String, phone: String? = nil) {
        guard case .section(let section) = part else { return }
        change { $0.add(text, phone: phone, to: section) }
    }

    func remove(_ id: PlanItem.ID) { change { $0.delete(id) } }

    func retrySave() {
        couldNotSave = !model.plan.retrySave()
        if !couldNotSave { model.forgetSavedDrafts() }
    }

    private func change(_ edit: (PlanStore) -> Void) {
        edit(model.plan)
        if model.plan.hasUnsavedChanges { couldNotSave = true } else { model.forgetSavedDrafts() }
    }

    // MARK: Moving

    func next() { go(to: step + 1) }
    func back() { go(to: step - 1) }

    private func go(to new: Int) {
        commit()
        goesBack = new < step
        step = min(max(new, 0), Self.last)
        if step == Self.last { model.settings.setup = .finished } else if step > 0 { model.settings.setup = .inProgress(step: step) }
        readDraft()
    }

    /// "Skip for now", and the X. Someone who has begun finds "Finish setting up" on Plan.
    func leave() {
        commit()
        if case .notStarted = model.settings.setup { model.closeSetup(.skipped) } else { model.closeSetup(model.settings.setup) }
        model.router.tab = .plan
    }

    /// "Open my plan", and after an import on the first screen.
    func finish() {
        commit()
        model.closeSetup(.finished)
        model.router.tab = .plan
    }

    // MARK: Half-typed text

    private var draftKey: DraftStore.Key? {
        switch part {
        case .section(let section): .setup(section)
        case .other: .setupOther
        case nil: nil
        }
    }

    private var draft: Draft? {
        get { draftKey.flatMap { model.drafts[$0] } }
        set { if let draftKey { model.drafts[draftKey] = newValue } }
    }

    private func readDraft() {
        let saved = draft.flatMap { model.isInPlan($0, draftKey) ? nil : $0 }
        baseText = saved?.baseText ?? model.plan.plan.other
        (text, phone) = (saved?.text ?? (part == .other ? model.plan.plan.other : ""), saved?.phone ?? "")
        pendingDraft?.cancel()
    }

    /// Writes the half-typed text now. Call when the app goes to the background.
    func keepDraft() {
        pendingDraft?.cancel()
        guard part != nil else { return }
        let isNew = part == .other ? text != baseText : hasTyped
        if isNew {
            draft = Draft(text: text, phone: phone, baseText: part == .other ? baseText : nil)
        } else if !model.plan.hasUnsavedChanges {
            draft = nil
        }
    }

    private func keepDraftSoon() {
        pendingDraft?.cancel()
        pendingDraft = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self?.keepDraft() }
        }
    }
}

extension AppModel {
    /// Half-typed text from a setup that never got to its Next, because the app was closed. It goes into the plan.
    func takeSetupDrafts() {
        for section in PlanSection.allCases {
            guard let draft = drafts[.setup(section)], !isInPlan(draft, .setup(section)) else { continue }
            plan.add(draft.text, phone: draft.phone, to: section)
        }
        if let draft = drafts[.setupOther], !isInPlan(draft, .setupOther) {
            plan.setOther(draft.text, since: draft.baseText ?? plan.plan.other)
        }
        if !plan.hasUnsavedChanges { forgetSavedDrafts() }
    }

    /// A draft whose words are in the plan already. It outlived them because the plan could not be saved then.
    func isInPlan(_ draft: Draft, _ key: DraftStore.Key?) -> Bool {
        switch key {
        case .setup(let section):
            let item = PlanItem(section: section, text: draft.text, phone: section == .contacts ? draft.phone : nil)
            return item.isBlank || PlanMerge.isCovered(item, by: plan.plan.items)
        case .setupOther:
            let now = plan.plan.other
            // Notes made shorter are part of the old ones too, and not saved yet.
            return now == draft.text || (now != draft.baseText && !PlanText.isBlank(draft.text) && PlanText.key(now).contains(PlanText.key(draft.text)))
        default: return false
        }
    }

    /// The plan is on the disk. Drafts that are in it are done.
    func forgetSavedDrafts() {
        for key in PlanSection.allCases.map(DraftStore.Key.setup) + [.setupOther] {
            if let draft = drafts[key], isInPlan(draft, key) { drafts[key] = nil }
        }
    }
}
