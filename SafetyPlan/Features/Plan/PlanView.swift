import SwiftUI

/// The whole plan on one page: seven sections, always in the same order, all looking alike.
struct PlanView: View {
    @Environment(AppModel.self) private var model
    @State private var saveFailed = false
    @State private var choosesContact = false
    @State private var flow: PlanImport?

    var body: some View {
        @Bindable var router = model.router
        CardPage(title: "plan.title") {
            PlanNotices()
            LazyVStack(spacing: 0) {
                ForEach(PlanPart.allCases) { part in
                    if part != PlanPart.allCases.first { PartLine() }
                    PartRow(part: part) { choosesContact = true }
                }
            }
            .card()
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("instructions.title", systemImage: "questionmark") { router.planSheet = .instructions }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("share.button", systemImage: "square.and.arrow.up") { router.planSheet = .share }
            }
        }
        .sheet(item: $router.planSheet, onDismiss: importOpenedFile) { sheet in
            switch sheet {
            case .edit(let part, let isWriting): EditorView(part: part, isWriting: isWriting, model: model)
            case .share: ShareView(model: model)
            case .instructions: InstructionsView()
            }
        }
        .modifier(OpenedFile(flow: flow))
        .onChange(of: router.openedFile, initial: true) { _, file in
            guard file != nil else { return }
            // The question goes over Plan. An open editor keeps its draft.
            if router.planSheet == nil { importOpenedFile() } else { router.planSheet = nil }
        }
        // The editor says so itself.
        .onChange(of: model.plan.hasUnsavedChanges) { _, failed in saveFailed = failed && router.planSheet == nil }
        .alert("problem.saveTitle", isPresented: $saveFailed) {
            Button("common.tryAgain") { model.plan.retrySave() }
            Button("common.ok", role: .cancel) {}
        } message: { Text("problem.saveText") }
        .contactPicker(isPresented: $choosesContact) { name, phone in model.plan.add(name, phone: phone, to: .contacts) }
    }

    private func importOpenedFile() {
        guard let file = model.router.openedFile else { return }
        model.router.openedFile = nil
        let new = PlanImport(store: model.plan, drafts: model.drafts)
        flow = new
        new.open(file)
    }
}

private struct OpenedFile: ViewModifier {
    let flow: PlanImport?

    func body(content: Content) -> some View {
        content.background { if let flow { Color.clear.importDialogs(flow) } }
    }
}

private struct PartLine: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View { RowLine(inset: typeSize.isAccessibilitySize ? 20 : 60) }
}

/// A section: its icon and name, then what the person wrote, or the question and a few examples.
private struct PartRow: View {
    let part: PlanPart
    let chooseContact: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        HStack(alignment: .top, spacing: 0) {
            if !isLarge { LineIcon(part.icon).padding(.top, 12).frame(minWidth: 46, alignment: .leading) }
            VStack(alignment: .leading, spacing: 0) {
                Button { edit() } label: {
                    HeadingRow(part.title, icon: isLarge ? part.icon : nil)
                        .padding(.top, isLarge ? 20 : 6).padding(.bottom, 6)
                        .frame(minHeight: 50)
                }
                .buttonStyle(RowButtonStyle())
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint(localized("plan.editSection", part.title))
                content
            }
        }
        .padding(.horizontal, isLarge ? 20 : 14)
        .padding(.bottom, 18)
    }

    @ViewBuilder private var content: some View {
        switch part {
        case .section(.contacts):
            let contacts = model.plan.items(in: .contacts)
            if contacts.isEmpty {
                question
                suggestion("contact.chooseFromPhone", icon: "plus", action: chooseContact)
                suggestion("contact.typeOwn", icon: "plus") { edit(isWriting: true) }
            } else {
                ForEach(contacts) { ContactRow(contact: $0) }
            }
        case .section(let section):
            let items = model.plan.items(in: section)
            if items.isEmpty {
                question
                ForEach(part.examples.prefix(3), id: \.self) { example in
                    Button { add(example, to: section) } label: { SuggestionLabel(icon: "plus", text: example, isOwn: true) }
                        .buttonStyle(RowButtonStyle())
                        .accessibilityHint(Text("common.add"))
                }
                suggestion("plan.writeYourOwn", icon: "pencil") { edit(isWriting: true) }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(items) { Words(text: $0.text) }
                }
                .contentShape(.rect)
                .onTapGesture { edit() }
            }
        case .other:
            if model.plan.plan.other.isEmpty {
                question
                suggestion("plan.writeYourOwn", icon: "pencil") { edit(isWriting: true) }
            } else {
                Words(text: model.plan.plan.other).contentShape(.rect).onTapGesture { edit() }
            }
        }
    }

    private var question: some View {
        Text(part.question).type(16).foregroundStyle(Color.quiet).padding(.bottom, 6)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func suggestion(_ key: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { SuggestionLabel(icon: icon, text: localized(key), isOwn: false) }.buttonStyle(RowButtonStyle())
    }

    private func edit(isWriting: Bool = false) { model.router.planSheet = .edit(part, isWriting: isWriting) }

    private func add(_ example: String, to section: PlanSection) {
        model.plan.add(example, to: section)
        if !model.plan.hasUnsavedChanges {
            AccessibilityNotification.Announcement(String(localized: "common.saved")).post()
        }
    }
}

/// An entry, in the person's own words.
private struct Words: View {
    let text: String

    var body: some View {
        Text(text).ownWords(text).foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
    }
}
