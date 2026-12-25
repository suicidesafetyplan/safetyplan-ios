import SwiftUI

/// Changes one section, with Cancel and Save.
struct EditorView: View {
    @State private var editor: PlanEditor
    private let startsWriting: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    /// Where the cursor is.
    @State private var writing: Field?
    /// Where to put the cursor. The number tells two requests for the same field apart.
    @State private var wanted: Wanted?
    @State private var asksToDiscard = false
    @State private var couldNotSave = false
    @State private var choosesContact = false

    private enum Field: Hashable {
        case text(PlanItem.ID), phone(PlanItem.ID), notes
    }

    private struct Wanted: Equatable {
        var field: Field
        var number: Int
    }

    init(part: PlanPart, isWriting: Bool, model: AppModel) {
        _editor = State(initialValue: PlanEditor(part: part, store: model.plan, drafts: model.drafts))
        startsWriting = isWriting
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { page in
                list.task(id: wanted) { await goToWanted(page) }
            }
        }
        .interactiveDismissDisabled(editor.hasChanges)
        .alert("problem.saveTitle", isPresented: $couldNotSave) {
            Button("common.tryAgain", action: save)
            Button("common.ok", role: .cancel) {}
        } message: { Text("problem.saveText") }
        .contactPicker(isPresented: $choosesContact) { name, phone in editor.add(name, phone: phone) }
        .onAppear(perform: start)
        .onChange(of: scenePhase) { _, phase in if phase != .active { editor.keepDraft() } }
        .onDisappear { editor.keepDraft() }
    }

    private var list: some View {
        List {
            Section {} header: {
                VStack(alignment: .leading, spacing: 16) {
                    Group {
                        if editor.hasRestoredDraft {
                            Text("editor.draftRestored").type(16, .semibold).foregroundStyle(Color.ink)
                        }
                        Text(editor.part.question).type(17).foregroundStyle(Color.ink)
                    }
                    .padding(.horizontal, 4)
                    // Only a list's own titles are headings.
                    .accessibilityRemoveTraits(.isHeader)
                    if editor.part == .section(.contacts) { chooseContact }
                }
                .onPage()
            }
            switch editor.part {
            case .other: notes
            case .section(.contacts): contacts
            case .section: entries
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(editor.part == .section(.contacts) ? 10 : 16)
        .listRowSpacing(editor.part == .section(.contacts) ? 10 : nil)
        // Shows the handles to drag by.
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .contentMargins(.top, 8, for: .scrollContent)
        .background(Color.page.ignoresSafeArea())
        .keepsBar()
        .navigationTitle(editor.part.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("common.cancel") { if editor.hasChanges { asksToDiscard = true } else { cancel() } }
                    .keyboardShortcut(.cancelAction)
                    .confirmationDialog("editor.discardTitle", isPresented: $asksToDiscard, titleVisibility: .visible) {
                        Button("editor.discard", action: cancel)
                        Button("editor.keepEditing", role: .cancel) {}
                    }
            }
            ToolbarItem(placement: .confirmationAction) { SaveButton(action: save) }
        }
    }

    private func start() {
        if startsWriting {
            write(in: editor.part == .other ? .notes : .text(editor.addBlank()))
        } else if editor.part != .other, editor.items.isEmpty {
            editor.addBlank()
        }
    }

    private func save() {
        writing = nil
        if editor.save() { dismiss() } else { couldNotSave = true }
    }

    private func cancel() {
        editor.cancel()
        dismiss()
    }

    // MARK: Lists

    @ViewBuilder private var entries: some View {
        Section {
            ForEach(editor.items) { item in
                EntryLayout {
                    removeButton(item)
                } content: {
                    WritingField(text: $editor[text: item.id], isWriting: isWriting(.text(item.id)), label: label("editor.itemLabel", item),
                                 // As in Reminders. Entries that came with line breaks keep them.
                                 onReturn: { editor.split(item.id, $0, $1) }, onDeleteEmpty: { editor.joinPrevious(item.id) })
                        .accessibilityActions { moves(item) }
                        .accessibilitySortPriority(1)
                        .padding(.vertical, 4)
                }
                .entryRow()
            }
            .onMove(perform: editor.move)
            Button { write(in: .text(editor.addBlank())) } label: {
                HStack(spacing: 14) {
                    Image(systemName: "plus").accessibilityHidden(true)
                    Text("editor.addAnother")
                }
                .type(17, .semibold).foregroundStyle(Color.action)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .padding(.leading, 15)
            }
            .buttonStyle(RowButtonStyle())
            .entryRow()
        }
        if !editor.examples.isEmpty {
            Section {} header: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("editor.tapExample").type(15, .semibold).foregroundStyle(Color.quiet)
                        .accessibilityAddTraits(.isHeader).padding(.horizontal, 4)
                    ExampleChips(examples: editor.examples) { example in withAnimation { editor.add(example) } }
                }
                .onPage()
            }
        }
    }

    private func isWriting(_ field: Field) -> Binding<Bool> {
        Binding { writing == field } set: { if $0 { writing = field } else if writing == field { writing = nil } }
    }

    private func write(in field: Field) { wanted = Wanted(field: field, number: (wanted?.number ?? 0) + 1) }

    /// Puts the cursor in a field that may not be on screen yet: a row far down doesn't exist before the list has
    /// scrolled to it.
    private func goToWanted(_ page: ScrollViewProxy) async {
        guard let field = wanted?.field else { return }
        for wait in [0, 50, 150, 400] {
            try? await Task.sleep(for: .milliseconds(wait))
            guard !Task.isCancelled else { return }
            // The field takes the cursor by itself as soon as it is there.
            if wait == 0 { writing = field } else if writing != field { return }
            if case .text(let id) = field { page.scrollTo(id) }
        }
    }

    private var chooseContact: some View {
        Button { choosesContact = true } label: { Label("contact.chooseFromPhone", systemImage: "person.2") }
            .buttonStyle(WideButtonStyle(look: .outlined))
    }

    @ViewBuilder private var contacts: some View {
        Section {
            ForEach(editor.items) { item in
                EntryLayout {
                    removeButton(item)
                } content: {
                    VStack(alignment: .leading, spacing: 0) {
                        ContactField(title: "contact.name", label: label("contact.nameLabel", item), text: $editor[text: item.id],
                                     isWriting: isWriting(.text(item.id)), kind: .name, id: Field.text(item.id), next: Field.phone(item.id))
                        RowLine()
                        ContactField(title: "contact.number", label: label("contact.numberLabel", item),
                                     text: $editor[phone: item.id],
                                     isWriting: isWriting(.phone(item.id)), kind: .number, id: Field.phone(item.id))
                    }
                    .accessibilityActions { moves(item) }
                    .accessibilitySortPriority(1)
                }
                .entryRow()
            }
            .onMove(perform: editor.move)
        }
        Section {} header: {
            Button { write(in: .text(editor.addBlank())) } label: { Label("editor.addAnother", systemImage: "plus") }
                .buttonStyle(WideButtonStyle(look: .tonal))
                .accessibilityRemoveTraits(.isHeader)
                .onPage()
        }
    }

    private var notes: some View {
        Section {
            WritingField(text: $editor.text, isWriting: isWriting(.notes), label: localized("editor.notesLabel"), showsPlaceholder: false, minHeight: 160)
                .padding(.vertical, 2)
                .listRowBackground(Color.card)
        }
    }

    // MARK: Pieces

    private func label(_ key: String, _ item: PlanItem) -> String {
        localized(key, String((editor.items.firstIndex { $0.id == item.id } ?? 0) + 1))
    }

    private func removeButton(_ item: PlanItem) -> some View {
        Button { withAnimation { editor.remove(item.id) } } label: {
            Image(systemName: "minus.circle").type(20).foregroundStyle(Color.quiet)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityLabel(item.isBlank ? localized("editor.removeEmptyItem") : localized("editor.removeItem", item.displayName))
    }

    @ViewBuilder private func moves(_ item: PlanItem) -> some View {
        if editor.canMove(item.id, by: -1) { Button("editor.moveUp") { editor.move(item.id, by: -1) } }
        if editor.canMove(item.id, by: 1) { Button("editor.moveDown") { editor.move(item.id, by: 1) } }
    }
}

/// The remove button before an entry, or under it when the text is very large, so that long words fit.
private struct EntryLayout<Remove: View, Content: View>: View {
    @ViewBuilder let remove: Remove
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 0) {
                content.padding(.leading, 14)
                remove
            }
        } else {
            HStack(spacing: 4) {
                remove
                content
            }
        }
    }
}

/// "Name  Sam", or one above the other when the text is very large.
struct ContactField: View {
    let title: LocalizedStringKey
    let label: String
    @Binding var text: String
    @Binding var isWriting: Bool
    let kind: WritingField.Kind
    let id: AnyHashable
    var next: AnyHashable?
    var roomBelow: CGFloat = 14
    var hasDone = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(title).type(16).foregroundStyle(Color.quiet).frame(minWidth: 62, alignment: .leading).accessibilityHidden(true)
            WritingField(text: $text, isWriting: $isWriting, label: label, showsPlaceholder: false, minHeight: 44, kind: kind, id: id, next: next,
                         roomBelow: roomBelow, hasDone: hasDone)
        }
        .padding(.vertical, 3)
        // The title is part of the field.
        .contentShape(.rect)
        .onTapGesture { isWriting = true }
    }
}

private extension View {
    /// The field comes before its buttons, so that VoiceOver names the handle to drag by after the field.
    func entryRow() -> some View {
        accessibilityElement(children: .contain)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 8))
            .listRowBackground(Color.card).listRowSeparatorTint(Color.hairline)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 48 }
    }

    /// On the page itself, as a section's header: rows are cut off at round corners.
    func onPage() -> some View {
        textCase(nil).frame(maxWidth: .infinity, alignment: .leading)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
    }
}
