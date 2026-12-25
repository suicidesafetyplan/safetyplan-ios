import SwiftUI

extension View {
    /// Shows the questions and answers of an import over this screen.
    func importDialogs(_ flow: PlanImport) -> some View { modifier(ImportDialogs(flow: flow)) }
}

private struct ImportDialogs: ViewModifier {
    let flow: PlanImport

    func body(content: Content) -> some View {
        content.alert(title, isPresented: Binding { flow.step != nil } set: { _ in }, presenting: flow.step) { step in
            switch step {
            case .confirm(let plan):
                Button("import.button") { next { flow.take(plan) } }
                cancel
            case .choose(let plan):
                Button("import.add") { next { flow.add(plan) } }
                Button("import.replace") { next { flow.replace(with: plan) } }
                cancel
            case .confirmRestore(let old):
                Button("import.restore") { next { flow.restore(old) } }
                cancel
            case .chooseRestore(let plans):
                ForEach(plans) { old in
                    Button(old.date.formatted(date: .long, time: .standard)) { next { flow.restore(old) } }
                }
                cancel
            case .message:
                Button("common.ok") { flow.step = nil }
            }
        } message: { step in
            Text(message(step))
        }
    }

    private var cancel: some View { Button("common.cancel", role: .cancel) { flow.step = nil } }

    /// One alert has to be gone before the next can appear.
    private func next(_ action: @escaping () -> Void) {
        flow.step = nil
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            action()
        }
    }

    private var title: String {
        switch flow.step {
        case .confirm: localized("import.confirmTitle")
        case .choose: localized("import.chooseTitle")
        case .confirmRestore, .chooseRestore: localized("import.restoreTitle")
        case .message(let title, _): title
        case nil: ""
        }
    }

    private func message(_ step: PlanImport.Step) -> String {
        switch step {
        case .confirm(let plan): localized("import.fileCount", PlanImport.count(plan))
        case .choose(let plan): localized("import.fileCount", PlanImport.count(plan)) + "\n" + localized("import.chooseText")
        case .confirmRestore(let old): localized("import.restoreText", old.date.formatted(date: .long, time: .shortened))
        case .chooseRestore: ""
        case .message(_, let text): text
        }
    }
}
