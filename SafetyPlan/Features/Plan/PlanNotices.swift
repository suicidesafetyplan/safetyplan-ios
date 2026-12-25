import SwiftUI

/// What may need the person's attention, above the plan. Usually nothing.
struct PlanNotices: View {
    @Environment(AppModel.self) private var model
    @State private var hidesOldPlan = false
    @State private var discarding: PlanPart?

    var body: some View {
        let plan = model.plan
        if plan.hasUnsavedChanges {
            NoticeCard(title: localized("problem.saveTitle"), text: localized("problem.saveText")) {
                Button("common.tryAgain") { plan.retrySave() }
            }
        }
        switch plan.notice {
        case .backupUsed(let date):
            NoticeCard(title: localized("problem.backupUsed", (date ?? plan.plan.updated ?? .now).formatted(date: .long, time: .shortened))) {
                Button("common.ok") { plan.notice = nil }
            }
        case .lost:
            NoticeCard(title: localized("problem.planTitle"), text: localized("problem.planText")) {
                FeedbackButton(country: model.crisis.help.entry ?? model.crisis.help.country) { Text("feedback.action") }
                Button("common.ok") { plan.notice = nil }
            }
        case nil: EmptyView()
        }
        if model.oldPlanIsIncomplete && !hidesOldPlan {
            NoticeCard(title: localized("problem.oldPlanTitle"),
                       text: localized("problem.oldPlanText") + "\n" + localized("problem.oldPlanNew")) {
                Button("common.tryAgain") { model.retryOldPlan() }
                Button("common.close") { hidesOldPlan = true }
            }
        }
        // Not behind the open editor.
        if model.router.planSheet == nil {
            ForEach(PlanPart.allCases.filter { model.drafts[$0.draftKey] != nil }) { part in
                NoticeCard(title: localized("plan.draftTitle", part.title)) {
                    Button("plan.draftContinue") { model.router.planSheet = .edit(part) }
                    Button("plan.draftDiscard") { discarding = part }
                }
                .confirmationDialog("editor.discardTitle", isPresented: Binding { discarding == part } set: { if !$0 { discarding = nil } },
                                    titleVisibility: .visible) {
                    Button("editor.discard") { model.drafts[part.draftKey] = nil }
                    Button("common.cancel", role: .cancel) {}
                }
            }
        }
        if let title = setupTitle { setupRow(title) }
    }

    private var setupTitle: LocalizedStringKey? {
        guard !model.settings.setupRowRemoved else { return nil }
        return switch model.settings.setup {
        case .inProgress: "plan.finishSetup"
        case .skipped: "plan.startSetup"
        case .notStarted, .finished: nil
        }
    }

    private func setupRow(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: 0) {
            Button { model.router.opensSetup = true } label: {
                HStack {
                    Text(title).type(17, .semibold).foregroundStyle(Color.action).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    RowArrow()
                }
                .padding(.leading, 18).padding(.vertical, 8).frame(minHeight: 56)
            }
            Button { withAnimation { model.settings.setupRowRemoved = true } } label: {
                Image(systemName: "xmark").type(16, .medium).foregroundStyle(Color.quiet)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .frame(minWidth: 48, minHeight: 56)
            }
            .accessibilityLabel(Text("plan.removeSetupRow"))
        }
        .buttonStyle(RowButtonStyle())
        .card(radius: 22)
    }
}
