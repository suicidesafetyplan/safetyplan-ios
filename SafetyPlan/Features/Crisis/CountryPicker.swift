import SwiftUI

/// Picks the country whose numbers Crisis shows.
struct CountryPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var search = CountrySearch(choices: [])
    @State private var query = ""

    var body: some View {
        let current = model.crisis.help.entry ?? model.crisis.help.country
        let found = search.matches(query)
        NavigationStack {
            List {
                Section {
                    // The one in use comes first, as long as nothing is typed.
                    let inUse = query.isEmpty ? found.first { $0.id == current } : nil
                    if let inUse { row(inUse, isInUse: true) }
                    ForEach(found.filter { $0 != inUse }) { row($0, isInUse: $0.id == current) }
                } header: {
                    Text(found.isEmpty && !search.isEmpty ? "country.noResults" : "country.explain").type(16).foregroundStyle(Color.ink)
                        .accessibilityRemoveTraits(.isHeader)
                        .textCase(nil)
                        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 12, trailing: 4))
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .background(Color.page.ignoresSafeArea())
            .keepsBar()
            .navigationTitle("country.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("common.cancel") { dismiss() } } }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("country.search"))
            .autocorrectionDisabled()
        }
        .onAppear { if search.isEmpty { search = CountrySearch(choices: model.crisis.countryChoices()) } }
    }

    private func row(_ choice: CountryChoice, isInUse: Bool) -> some View {
        Button {
            model.crisis.choose(choice.id)
            dismiss()
        } label: {
            HStack {
                Text(choice.name).type(17, isInUse ? .semibold : .regular).foregroundStyle(Color.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isInUse { Image(systemName: "checkmark").type(17, .semibold).foregroundStyle(Color.action).accessibilityHidden(true) }
            }
            .frame(minHeight: 50)
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityAddTraits(isInUse ? .isSelected : [])
        .listRowInsets(EdgeInsets(top: 0, leading: 18, bottom: 0, trailing: 18))
        .listRowBackground(Color.card).listRowSeparatorTint(Color.hairline)
    }
}

/// Finds a country as people type it: without accents, capitals or punctuation, in the app's language, or by its
/// two letters. Names that start with the words come first.
struct CountrySearch {
    private let choices: [(choice: CountryChoice, key: String)]
    private let locale: Locale

    init(choices: [CountryChoice], locale: Locale = .appLanguage) {
        self.locale = locale
        self.choices = choices.map { ($0, Self.key($0.name, locale)) }
    }

    var isEmpty: Bool { choices.isEmpty }

    func matches(_ query: String) -> [CountryChoice] {
        let key = Self.key(query, locale)
        guard !key.isEmpty else { return choices.map(\.choice) }
        let code = PlanText.trimmed(query).uppercased()
        let starts = choices.filter { $0.key.hasPrefix(key) || $0.choice.id.prefix(2) == code }
        let contains = choices.filter { row in row.key.contains(key) && !starts.contains { $0.choice == row.choice } }
        return (starts + contains).map(\.choice)
    }

    private static func key(_ text: String, _ locale: Locale) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale).filter { $0.isLetter || $0.isNumber }
    }
}

/// "Are you in Spain?", once for each country, when the phone's time zone is in another one than the numbers.
struct CountryQuestion: View {
    let chooseCountry: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        if let country = model.crisis.suggestedCountry {
            let name = CrisisModel.name(of: country)
            let current = model.crisis.help.country.map { CrisisModel.name(of: $0) }
            VStack(alignment: .leading, spacing: 8) {
                Text(localized("country.suggestTitle", name)).type(22, .bold, relativeTo: .title2).foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                if let current { Text(localized("country.suggestText", name, current)).type(17).foregroundStyle(Color.quiet).padding(.bottom, 6) }
                Button(localized("country.suggestYes", name)) { answer(country, true) }.buttonStyle(WideButtonStyle())
                if let current {
                    Button(localized("country.suggestNo", current)) { answer(country, false) }.buttonStyle(WideButtonStyle(look: .tonal))
                } else {
                    Button("country.choose", action: chooseCountry).buttonStyle(WideButtonStyle(look: .tonal))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .card(radius: 30)
            .overlay { RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Color.action, lineWidth: 2) }
        }
    }

    private func answer(_ country: String, _ switchTo: Bool) {
        withAnimation { model.crisis.answerSuggestion(country, switchTo: switchTo) }
    }
}
