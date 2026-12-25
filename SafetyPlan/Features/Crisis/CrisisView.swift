import SwiftUI

/// Whom to call or text now. Everything here works offline.
struct CrisisView: View {
    /// Opened from setup: no invitation to add contacts, which is a step of its own there.
    var isInSetup = false
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var router = model.router
        let help = model.crisis.help
        let cards = help.cards
        CardPage(title: "crisis.title") {
            if model.cannotOpenPlan {
                NoticeCard(title: localized("problem.planTitle"), text: localized("problem.planText")) {
                    Button("common.tryAgain") { model.becameActive() }
                }
            }
            CountryQuestion { router.crisisSheet = .country }
            EmergencyPart(help: help)
            HelplinePart(help: help, cards: cards) { router.crisisSheet = .country }
            // The person's own people come before more helplines, unless those are the only ones here.
            if help.main == nil { MoreLines(lines: cards.more) }
            contacts
            if help.main != nil { MoreLines(lines: cards.more) }
            SmallHeading(text: localized("crisis.goInPerson"))
            VStack(spacing: 0) {
                MapRow(search: .urgentCare, icon: "icon-place")
                RowLine(inset: 56)
                MapRow(search: .emergencyDepartment, icon: "icon-hospital")
            }
            .card()
            VStack(spacing: 0) {
                CountryRow(help: help) { router.crisisSheet = .country }
                RowLine()
                FeedbackRow(country: help.entry ?? help.country)
            }
            .padding(.horizontal, 16)
        }
        .keepsBar()
        .sheet(item: $router.crisisSheet) { sheet in
            switch sheet {
            case .country: CountryPicker()
            case .newContact: EditorView(part: .section(.contacts), isWriting: true, model: model)
            }
        }
    }

    @ViewBuilder private var contacts: some View {
        let contacts = model.plan.contactsWithNumber
        if !contacts.isEmpty {
            SmallHeading(text: localized("crisis.contacts"))
            VStack(spacing: 0) { ForEach(contacts) { ContactRow(contact: $0) } }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .card()
        } else if !isInSetup && model.plan.items(in: .contacts).isEmpty {
            SmallHeading(text: localized("crisis.contacts"))
            NoContacts()
        }
    }
}

// MARK: Emergency

/// The large red button, and the other emergency numbers under it.
private struct EmergencyPart: View {
    let help: CrisisHelp
    @Environment(\.phoneAbility) private var ability

    var body: some View {
        let choices = EmergencyChoice.all(help.emergency)
        if let first = choices.first {
            EmergencyButton(choice: first)
            if !ability.canCall {
                Text("crisis.cantCall").type(16).foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16)
            }
            if choices.count > 1 { OtherEmergencyNumbers(choices: Array(choices.dropFirst())) }
        } else if let country = help.country {
            Text(localized("crisis.noEmergencyNumber", CrisisModel.name(of: country)))
                .type(18, .semibold).foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .card()
        }
    }
}

private struct EmergencyButton: View {
    let choice: EmergencyChoice
    @Environment(\.phoneAbility) private var ability
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let number = choice.number
        if ability.canCall, let url = number.callURL {
            LinkButton(url: url, number: number.display, problem: "crisis.cantCall") {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))
                layout {
                    Image(systemName: "phone").type(28, .regular, relativeTo: .title).accessibilityHidden(true)
                    words(localized("crisis.call", number.display.asNumber), size: 26)
                }
                .modifier(RedCard())
            }
            .buttonStyle(RowButtonStyle())
        } else {
            VStack(alignment: .leading, spacing: 14) {
                words(number.display.asNumber, size: 44)
                CopyButton(number: number.display).buttonStyle(WideButtonStyle(look: .white(.emergencyOnWhite)))
            }
            .modifier(RedCard())
        }
    }

    private func words(_ title: String, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).type(size, .bold, relativeTo: .title)
            if !choice.title.isEmpty { Text(choice.title).type(17) }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private struct RedCard: ViewModifier {
        func body(content: Content) -> some View {
            content.foregroundStyle(.white).padding(20)
                .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
                .background(Color.emergency, in: .rect(cornerRadius: 30, style: .continuous))
        }
    }
}

/// Police, ambulance or fire on a number of their own: two beside each other.
private struct OtherEmergencyNumbers: View {
    let choices: [EmergencyChoice]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = typeSize >= .xxxLarge ? 1 : 2
        VStack(spacing: 8) {
            ForEach(Array(stride(from: 0, to: choices.count, by: columns)), id: \.self) { start in
                HStack(spacing: 8) {
                    ForEach(choices[start..<min(start + columns, choices.count)]) { OtherEmergencyButton(choice: $0) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct OtherEmergencyButton: View {
    let choice: EmergencyChoice
    @Environment(\.phoneAbility) private var ability

    var body: some View {
        let number = choice.number
        if ability.canCall, let url = number.callURL {
            LinkButton(url: url, number: number.display, problem: "crisis.cantCall") {
                HStack(spacing: 12) {
                    Image(systemName: "phone").type(19, .medium).accessibilityHidden(true)
                    words(localized("crisis.call", number.display.asNumber))
                }
                .modifier(Surface())
            }
            .buttonStyle(RowButtonStyle())
        } else {
            HStack(spacing: 8) {
                words(number.display.asNumber)
                CopyButton(number: number.display).buttonStyle(RoundButtonStyle())
            }
            .modifier(Surface())
        }
    }

    private func words(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).type(18, .semibold).foregroundStyle(Color.emergencyWords)
            if !choice.title.isEmpty { Text(choice.title).type(15).foregroundStyle(Color.quiet) }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private struct Surface: ViewModifier {
        func body(content: Content) -> some View {
            content.foregroundStyle(Color.emergencyWords)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 64, maxHeight: .infinity)
                .card(radius: 22)
        }
    }
}

// MARK: Helplines

/// The main helpline on its blue card and the text line on its own, or what to do where there is none.
private struct HelplinePart: View {
    let help: CrisisHelp
    let cards: CrisisHelp.Cards
    let chooseCountry: () -> Void

    var body: some View {
        if let main = cards.main.first {
            VStack(alignment: .leading, spacing: 14) {
                LineWords(line: main, size: 23, words: .white, quiet: .white.opacity(0.92))
                LineButton(line: main, look: .white(.onWhite), size: 22, minHeight: 62)
                ForEach(cards.main.dropFirst(), id: \.self) {
                    LineButton(line: $0, look: .white(.onWhite), size: 18, minHeight: 54, explains: true, namesAction: true)
                }
            }
            .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.mainFill, in: .rect(cornerRadius: 30, style: .continuous))
        }
        if let text = cards.text.first {
            VStack(alignment: .leading, spacing: 12) {
                LineWords(line: text, size: 20)
                LineButton(line: text, size: 18, minHeight: 54, explains: !cards.main.contains { $0.kind == .text })
                ForEach(cards.text.dropFirst(), id: \.self) { LineButton(line: $0, size: 18, minHeight: 54, namesAction: true) }
            }
            .padding(.horizontal, 20).padding(.vertical, 18)
            .card()
        }
        if help.country == nil {
            notice(localized("country.choose"), localized("country.chooseText")) {
                Button("country.choose", action: chooseCountry).buttonStyle(WideButtonStyle())
                findAHelpline
            }
        } else if help.showsFindAHelpline {
            notice(localized("crisis.noLineTitle", CrisisModel.name(of: help.entry ?? help.country ?? "")), localized("crisis.noLineText")) {
                findAHelpline
            }
        }
    }

    private var findAHelpline: some View {
        LinkButton(url: CrisisHelp.findAHelplineURL) { Text("crisis.openFindahelpline") }.buttonStyle(WideButtonStyle(look: .tonal))
    }

    private func notice(_ title: String, _ text: String, @ViewBuilder buttons: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).type(20, .bold, relativeTo: .title3).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            Text(text).type(16).foregroundStyle(Color.quiet).padding(.bottom, 6)
            buttons()
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.vertical, 18)
        .card()
    }
}

/// A helpline's name, whom it is for, and the small print.
private struct LineWords: View {
    let line: CrisisLine
    let size: CGFloat
    var words = Color.ink
    var quiet = Color.quiet

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(line.spokenName).type(size, .bold, relativeTo: size > 18 ? .title3 : .body).foregroundStyle(words)
                .accessibilityAddTraits(.isHeader)
            if let audience = line.audienceTitle { Text(audience).type(16, .semibold).foregroundStyle(words) }
            Group {
                let details = line.details()
                if !details.isEmpty { Text(details.joined(separator: " · ")) }
                if let languages = line.languagesTitle() { Text(languages) }
            }
            .type(15).foregroundStyle(quiet)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What to do with a helpline: a button, or the number with Copy when it can't be dialed from here.
private struct LineButton: View {
    let line: CrisisLine
    var look = WideButtonStyle.Look.tonal
    var size: CGFloat = 17
    var minHeight: CGFloat = 50
    /// Says why there is no button. Once on the screen is enough.
    var explains = false
    /// Says "Text 988" and not only "988" where there is no button, because the card has "988" to call too.
    var namesAction = false
    @Environment(\.phoneAbility) private var ability
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let url = line.action, line.canOpen(with: ability) {
            LinkButton(url: url, number: line.kind == .web ? nil : line.display, problem: problem) {
                Label(line.actionTitle.keepingTogether(line.display, unless: typeSize.isAccessibilitySize), systemImage: icon)
            }
            .buttonStyle(WideButtonStyle(look: look, size: size, minHeight: minHeight))
        } else {
            VStack(alignment: .leading, spacing: 10) {
                let isNumberOnly = line.keyword == nil && !namesAction
                Text(isNumberOnly ? line.display.asNumber : line.actionTitle)
                    .type(isNumberOnly ? 28 : 22, .bold, relativeTo: .title)
                    .foregroundStyle(look == .tonal ? Color.ink : .white)
                if line.isDialedByHand || (explains && line.kind == .text) {
                    Text(line.isDialedByHand ? "crisis.dialByHand" : "crisis.cantText").type(16)
                        .foregroundStyle(look == .tonal ? Color.quiet : .white.opacity(0.92))
                }
                CopyButton(number: line.display).buttonStyle(WideButtonStyle(look: look))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var icon: String {
        switch line.kind {
        case .call: "phone"
        case .text, .whatsapp: "message"
        case .web: line.audience == .deaf ? "safari" : "bubble.left.and.bubble.right"
        }
    }

    private var problem: String {
        switch line.kind {
        case .call: "crisis.cantCall"
        case .text: "crisis.cantText"
        case .whatsapp, .web: "problem.cantOpen"
        }
    }
}

private extension String {
    /// Doesn't break a number over two lines. Very large text has to.
    func keepingTogether(_ number: String, unless isLarge: Bool) -> String {
        isLarge ? self : replacingOccurrences(of: number, with: number.replacingOccurrences(of: " ", with: "\u{00A0}").replacingOccurrences(of: "-", with: "\u{2011}"))
    }
}

extension CrisisLine {
    /// Whether this device can do what the line's button says.
    func canOpen(with ability: PhoneAbility) -> Bool {
        switch kind {
        case .call: ability.canCall && dial != nil
        case .text: ability.canTextHelplines
        case .whatsapp, .web: true
        }
    }
}

private struct MoreLines: View {
    let lines: [CrisisLine]

    var body: some View {
        if !lines.isEmpty {
            SmallHeading(text: localized("crisis.moreLines"))
            VStack(spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    if index > 0 { RowLine(inset: 20) }
                    VStack(alignment: .leading, spacing: 12) {
                        LineWords(line: line, size: 18)
                        LineButton(line: line)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 18)
                }
            }
            .card()
        }
    }
}

// MARK: The rest

private struct NoContacts: View {
    @Environment(AppModel.self) private var model
    @State private var choosesContact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(PlanPart.section(.contacts).question).type(16).foregroundStyle(Color.quiet)
                .fixedSize(horizontal: false, vertical: true).padding(.bottom, 6)
            Button { choosesContact = true } label: { SuggestionLabel(icon: "plus", text: localized("contact.chooseFromPhone"), isOwn: false) }
            Button { model.router.crisisSheet = .newContact } label: { SuggestionLabel(icon: "plus", text: localized("contact.typeOwn"), isOwn: false) }
        }
        .buttonStyle(RowButtonStyle())
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 8)
        .card()
        .contactPicker(isPresented: $choosesContact) { name, phone in model.plan.add(name, phone: phone, to: .contacts) }
    }
}

private struct MapRow: View {
    let search: MapSearch
    let icon: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LinkButton(url: search.url) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 14))
            layout {
                LineIcon(icon, size: 24)
                HStack {
                    Text(search.title).type(17).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    RowArrow()
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            .frame(minHeight: 60)
        }
        .buttonStyle(RowButtonStyle())
    }
}

/// "Numbers for United States  Change"
struct CountryRow: View {
    let help: CrisisHelp
    let change: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: change) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                HStack(spacing: 10) {
                    LineIcon("guide-resources", size: 22)
                    Text(words).type(16).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if help.country != nil { Text("common.change").type(16, .semibold).foregroundStyle(Color.action) }
            }
            .padding(.vertical, 8).frame(minHeight: 52)
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityElement(children: .combine)
    }

    private var words: AttributedString {
        guard let id = help.entry ?? help.country else { return AttributedString(localized("country.choose")) }
        let name = CrisisModel.name(of: id)
        var text = AttributedString(localized("country.inUse", name))
        if let range = text.range(of: name) { text[range].inlinePresentationIntent = .stronglyEmphasized }
        return text
    }
}

/// "Wrong number or missing plan? Tell us"
struct FeedbackRow: View {
    let country: String?

    var body: some View {
        FeedbackButton(country: country) {
            HStack(spacing: 10) {
                LineIcon("icon-mail", size: 22)
                (Text("feedback.question").foregroundStyle(Color.ink) + Text(verbatim: " ")
                    + Text("feedback.action").foregroundStyle(Color.action).fontWeight(.semibold))
                    .type(16).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 8).frame(minHeight: 52)
        }
        .buttonStyle(RowButtonStyle())
    }
}

/// Opens an email to the makers of the app, or shows the address where there is no email app.
struct FeedbackButton<Label: View>: View {
    let country: String?
    @ViewBuilder let label: Label
    @Environment(\.openURL) private var openURL
    @State private var hasNoMail = false

    var body: some View {
        Button { openURL(Feedback.url(country: country)) { accepted in hasNoMail = !accepted } } label: { label }
            .alert(localized("feedback.noMail", Feedback.email), isPresented: $hasNoMail) {
                Button("feedback.copyEmail") { UIPasteboard.general.string = Feedback.email }
                Button("common.close", role: .cancel) {}
            }
    }
}
