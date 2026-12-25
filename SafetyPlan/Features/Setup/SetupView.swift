import SwiftUI

/// Setup for a new person. "Get help now" is on the first screen. The steps after it are only about the plan.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var flow: SetupFlow

    init(model: AppModel) { _flow = State(initialValue: SetupFlow(model: model)) }

    var body: some View {
        @Bindable var router = model.router
        NavigationStack {
            Group {
                switch flow.step {
                case 0: SetupFirst(flow: flow)
                case SetupFlow.last: SetupLast(flow: flow)
                default: if let part = flow.part { SetupStep(flow: flow, part: part, number: flow.step) }
                }
            }
            .id(flow.step)
            .transition(StepSlide(flow: flow))
            .modifier(EdgeSwipe(isOn: flow.step > 0) { flow.slide { flow.back() } })
            .keepsBar()
            // Seen only as the name of the back button on Crisis: the steps show their number in its place.
            .navigationTitle(router.showsHelpInSetup ? "setup.backToSetup" : "common.appName")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $router.showsHelpInSetup) { CrisisView(isInSetup: true) }
        }
        .alert("problem.saveTitle", isPresented: $flow.couldNotSave) {
            Button("common.tryAgain") { flow.retrySave() }
            Button("common.ok", role: .cancel) {}
        } message: { Text("problem.saveText") }
        .onChange(of: scenePhase) { _, phase in if phase != .active { flow.keepDraft() } }
        .onAppear { flow.begin() }
        // Also when an app icon shortcut opens the plan.
        .onDisappear { flow.commit() }
        .modifier(SetupImport(flow: flow))
    }
}

/// A plan file opened while setup is on screen, or chosen on its first screen.
private struct SetupImport: ViewModifier {
    let flow: SetupFlow
    @Environment(AppModel.self) private var model
    @State private var importing: PlanImport?
    @State private var before: Plan?

    func body(content: Content) -> some View {
        content
            .background { if let importing { Color.clear.importDialogs(importing) } }
            .onChange(of: model.router.openedFile, initial: true) { _, file in
                guard let file else { return }
                model.router.openedFile = nil
                flow.commit()
                before = model.plan.plan
                let new = PlanImport(store: model.plan, drafts: model.drafts)
                importing = new
                new.open(file)
            }
            .onChange(of: importing?.step) { _, step in
                // The last message was closed. On the first screen, someone who has brought a plan is done.
                guard step == nil, let before, !model.plan.plan.hasSameContent(as: before) else { return }
                self.before = nil
                if flow.step == 0 { flow.finish() }
            }
    }
}

private extension SetupFlow {
    /// A word that is still being composed (Japanese, Chinese) is taken as it stands, or it would stay in the field too.
    func addTyped() {
        UIApplication.shared.sendAction(#selector(GrowingTextView.finishWord), to: nil, from: nil, for: nil)
        withAnimation { commit() }
    }

    /// Moves to another step, side by side. The keyboard goes first, or it would stay until the old step is gone.
    func slide(_ move: () -> Void) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(.smooth(duration: 0.35), move)
    }
}

/// The new step comes in from the side it is on, and pushes the old one out. Only a fade with Reduce Motion.
private struct StepSlide: Transition {
    let flow: SetupFlow

    func body(content: Content, phase: TransitionPhase) -> some View { content.modifier(Slide(flow: flow, phase: phase)) }

    private struct Slide: ViewModifier {
        let flow: SetupFlow
        let phase: TransitionPhase
        @Environment(\.layoutDirection) private var direction
        @Environment(\.accessibilityReduceMotion) private var isStill

        func body(content: Content) -> some View {
            let side: CGFloat = isStill ? 0 : phase.value * (flow.goesBack ? 1 : -1) * (direction == .rightToLeft ? -1 : 1)
            content
                .visualEffect { view, page in view.offset(x: side * page.size.width) }
                .opacity(isStill && !phase.isIdentity ? 0 : 1)
        }
    }
}

/// The buttons stay at the bottom of the screen. With very large text or in landscape they come after the
/// content instead, so that they never cover it.
private struct SetupPage<Content: View, Bar: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let bar: Bar
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        // One view for both, or turning the phone would take the cursor out of the field.
        let isInPage = typeSize.isAccessibilitySize || height == .compact
        CardPage(spacing: 0) {
            content
            if isInPage { bar.padding(.top, 28) }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isInPage {
                bar.padding(.horizontal, Metrics.margin).padding(.top, 10).padding(.bottom, 8)
                    .readableWidth()
                    .background { Color.page.ignoresSafeArea(edges: .bottom) }
            }
        }
    }
}

/// Back, where every iPhone screen has it.
private struct BackItem: ToolbarContent {
    let flow: SetupFlow

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { flow.slide { flow.back() } } label: { Image(systemName: "chevron.backward") }.accessibilityLabel(Text("common.back"))
        }
    }
}

/// A swipe from the edge goes back, as it does on every other screen.
private struct EdgeSwipe: ViewModifier {
    let isOn: Bool
    let back: () -> Void
    @Environment(\.layoutDirection) private var direction
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { drag in
                let isMirrored = direction == .rightToLeft
                let start = isMirrored ? width - drag.startLocation.x : drag.startLocation.x
                let distance = isMirrored ? -drag.translation.width : drag.translation.width
                if start < 24, distance > 70, distance > 2 * abs(drag.translation.height) { back() }
            }, isEnabled: isOn)
    }
}

// MARK: First screen

private struct SetupFirst: View {
    let flow: SetupFlow
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choosesCountry = false
    @State private var choosesFile = false

    var body: some View {
        SetupPage {
            title.padding(.top, 48)
            // With very large text, help comes straight after the name, so that it is on the screen.
            if typeSize.isAccessibilitySize {
                help.padding(.vertical, 18)
                intro
            } else {
                intro.padding(.top, 14).padding(.bottom, 24)
                help
            }
            CountryRow(help: model.crisis.help) { choosesCountry = true }.padding(.horizontal, 18).padding(.top, 8)
        } bar: {
            VStack(spacing: 10) {
                Button("setup.start") { flow.slide { flow.next() } }.buttonStyle(WideButtonStyle())
                Button("setup.skipForNow") { flow.leave() }.buttonStyle(WideButtonStyle(look: .tonal))
                Button("setup.import") { choosesFile = true }.buttonStyle(TextButtonStyle()).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $choosesCountry) { CountryPicker() }
        .fileImporter(isPresented: $choosesFile, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { model.router.openedFile = url }
        }
        // An app icon shortcut opens Crisis over everything.
        .onChange(of: model.router.showsHelpInSetup) { _, shows in if shows { choosesCountry = false } }
        // The question about an opened file can't appear under the list.
        .onChange(of: model.router.openedFile) { _, file in if file != nil { choosesCountry = false } }
    }

    private var title: some View {
        Heading(localized("common.appName"), size: 42, weight: .bold, relativeTo: .largeTitle)
            .accessibilityAddTraits(.isHeader).padding(.horizontal, 4)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("setup.intro").type(20).foregroundStyle(Color.ink).lineSpacing(3)
            Text(UIDevice.current.userInterfaceIdiom == .phone ? "setup.privacy" : "setup.privacyDevice").type(17).foregroundStyle(Color.quiet)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4)
    }

    private var help: some View {
        Button { model.router.showsHelpInSetup = true } label: {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                Image(systemName: "phone").type(24, .regular, relativeTo: .title2).foregroundStyle(Color.action).accessibilityHidden(true)
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("setup.getHelp").type(21, .bold, relativeTo: .title3).foregroundStyle(Color.ink)
                        let numbers = model.crisis.help.summary
                        if !numbers.isEmpty { Text(numbers).type(15).foregroundStyle(Color.quiet) }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    RowArrow()
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .frame(minHeight: 84)
            .card()
            .overlay { RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).strokeBorder(Color.action, lineWidth: 2) }
        }
        .buttonStyle(RowButtonStyle())
    }
}

extension CrisisHelp {
    /// "911, 988, and Crisis Text Line"
    var summary: String {
        let names = [emergency.first?.display.asNumber, main.map { $0.kind == .call ? $0.display.asNumber : $0.name.isolated }, text?.name.isolated]
        return names.compactMap(\.self).formatted(.list(type: .and).locale(.appLanguage))
    }
}

// MARK: A step

private struct SetupStep: View {
    @Bindable var flow: SetupFlow
    let part: PlanPart
    let number: Int
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Where the cursor is in a contact.
    @State private var writing: Field?
    /// The cursor in the field for an entry or in the notes.
    @State private var isWriting = false
    @AccessibilityFocusState private var isRead: Bool
    @State private var choosesContact = false

    private enum Field { case text, phone }

    var body: some View {
        SetupPage {
            heading
            Text(part.question).type(17).foregroundStyle(Color.ink).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4).padding(.bottom, 18)
            Group {
                switch part {
                case .section(.contacts): contacts
                case .section: entries
                case .other: notes
                }
            }
            // Add makes room for itself, and what is below moves with it.
            .animation(.default, value: flow.canAdd)
        } bar: {
            // Add is the only filled button while something is typed. Next is only words then, and still keeps the entry.
            Button("common.next") { flow.slide { flow.next() } }
                .buttonStyle(WideButtonStyle(look: flow.canAdd ? .words : .filled))
                .animation(.default, value: flow.canAdd)
        }
        .toolbar {
            BackItem(flow: flow)
            ToolbarItem(placement: .principal) {
                let step = number.formatted(.number.locale(.appLanguage)), total = (SetupFlow.last - 1).formatted(.number.locale(.appLanguage))
                Text(localized("setup.stepOf", step, total)).type(17, .medium).foregroundStyle(Color.quiet)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityLabel(localized("setup.stepOfLabel", step, total))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { flow.leave() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("setup.leave"))
            }
        }
        .contactPicker(isPresented: $choosesContact) { name, phone in withAnimation { flow.add(name, phone: phone) } }
        .task { isRead = true }
    }

    private func isWriting(_ field: Field) -> Binding<Bool> {
        Binding { writing == field } set: { if $0 { writing = field } else if writing == field { writing = nil } }
    }

    private var heading: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            LineIcon(part.icon, size: 30).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 5 }
            Heading(part.title, size: 27, weight: .bold, relativeTo: .title)
                .accessibilityAddTraits(.isHeader).accessibilityFocused($isRead)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4).padding(.top, 4).padding(.bottom, 8)
    }

    // MARK: Lists

    @ViewBuilder private var entries: some View {
        VStack(spacing: 0) {
            ForEach(flow.items(in: part)) { item in
                AddedRow(item: item) { flow.remove(item.id) }
                RowLine(inset: 52)
            }
            HStack(spacing: 0) {
                LineIcon("icon-pen", size: 22).padding(.horizontal, 14)
                WritingField(text: $flow.text, isWriting: $isWriting, label: localized("plan.writeYourOwn"),
                             roomBelow: AddButton.room) { done, rest in withAnimation { flow.split(done, rest) } }
                    .padding(.vertical, 5)
            }
            .frame(minHeight: 52)
            .contentShape(.rect)
            .onTapGesture { isWriting = true }
            if flow.canAdd {
                AddButton { flow.addTyped(); isWriting = true }.padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 14)
            }
        }
        .card()
        let examples = flow.examples(for: part)
        if !examples.isEmpty {
            smallHeading("editor.tapExample")
            ExampleChips(examples: examples) { example in
                withAnimation { flow.add(example) }
                if !flow.couldNotSave { AccessibilityNotification.Announcement(String(localized: "common.saved")).post() }
            }
        }
    }

    @ViewBuilder private var contacts: some View {
        let items = flow.items(in: part)
        if !items.isEmpty {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    if item != items.first { RowLine(inset: 52) }
                    AddedRow(item: item) { flow.remove(item.id) }
                }
            }
            .card()
            .padding(.bottom, 16)
        }
        Button { choosesContact = true } label: { Label("contact.chooseFromPhone", systemImage: "person.2") }
            .buttonStyle(WideButtonStyle(look: .outlined))
        smallHeading("contact.orType")
        VStack(spacing: 0) {
            ContactField(title: "contact.name", label: localized("contact.name"), text: $flow.text, isWriting: isWriting(.text),
                         kind: .name, id: Field.text, next: Field.phone, roomBelow: AddButton.room)
            RowLine()
            ContactField(title: "contact.number", label: localized("contact.number"), text: $flow.phone, isWriting: isWriting(.phone),
                         kind: .number, id: Field.phone, roomBelow: AddButton.room, hasDone: false)
            if flow.canAdd { AddButton { flow.addTyped(); writing = nil }.padding(.vertical, 12) }
        }
        .padding(.horizontal, 18).padding(.vertical, 2)
        .card()
    }

    private var notes: some View {
        WritingField(text: flow.part == part ? $flow.text : .constant(model.plan.plan.other), isWriting: $isWriting, label: localized("editor.notesLabel"), minHeight: 120)
            .padding(.horizontal, 18).padding(.vertical, 6)
            .card()
    }

    private func smallHeading(_ key: LocalizedStringKey) -> some View {
        Text(key).type(15, .semibold).foregroundStyle(Color.quiet).accessibilityAddTraits(.isHeader)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4).padding(.top, 24).padding(.bottom, 8)
    }
}

/// Puts what is typed into the plan. The most prominent button on the screen while there is something to add.
private struct AddButton: View {
    /// Kept clear under the field being typed in, so that the button is never behind the keyboard.
    static let room: CGFloat = 84
    let action: () -> Void

    var body: some View {
        Button(action: action) { Label("common.add", systemImage: "plus") }.buttonStyle(WideButtonStyle())
    }
}

/// Something already in the plan, with a button to take it out.
private struct AddedRow: View {
    let item: PlanItem
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button { withAnimation { remove() } } label: {
                Image(systemName: "minus.circle").type(20).foregroundStyle(Color.quiet)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityLabel(localized("editor.removeItem", item.displayName))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.displayName.isolated).ownWords(item.displayName).foregroundStyle(Color.ink)
                if let phone = item.phone, item.displayName != phone { Text(phone.isolated).type(15).foregroundStyle(Color.quiet) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10).padding(.trailing, 14)
            .accessibilityElement(children: .combine)
            .accessibilitySortPriority(1)
        }
        .padding(.leading, 4)
        .accessibilityElement(children: .contain)
    }
}

// MARK: Last screen

private struct SetupLast: View {
    let flow: SetupFlow
    @Environment(AppModel.self) private var model
    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        let isEmpty = model.plan.plan.isEmpty
        SetupPage {
            Heading(localized(isEmpty ? "setup.doneTitleEmpty" : "setup.doneTitle"), size: 27, weight: .bold, relativeTo: .title)
                .accessibilityAddTraits(.isHeader).accessibilityFocused($isRead)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4).padding(.top, 4).padding(.bottom, 16)
            VStack(spacing: 0) {
                row("tab-plan", isEmpty ? "setup.doneFindEmpty" : "setup.doneFind")
                RowLine(inset: 56)
                row("icon-pen", "setup.doneEdit")
                RowLine(inset: 56)
                row("icon-share", "setup.doneShare")
            }
            .card()
        } bar: {
            Button("setup.openPlan") { flow.finish() }.buttonStyle(WideButtonStyle())
        }
        .toolbar {
            BackItem(flow: flow)
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
        }
        .task { isRead = true }
    }

    private func row(_ icon: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            LineIcon(icon, size: 24)
            Text(text).type(17).foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 18).padding(.vertical, 10).frame(minHeight: 60)
        .accessibilityElement(children: .combine)
    }
}
