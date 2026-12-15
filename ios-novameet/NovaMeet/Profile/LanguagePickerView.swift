import SwiftUI

/// Multi-select list of languages (ISO codes) with a maximum count.
struct LanguagePickerView: View {
    let title: String
    @Binding var selection: [String]
    let limit: Int
    let excluded: [String]
    @State private var query = ""

    /// Common languages first, then every other language the phone knows a French name for.
    static let all: [String] = {
        let common = SignUpFlowView.languages.map(\.code)
        let others = Locale.LanguageCode.isoLanguageCodes
            .map(\.identifier)
            .filter { $0.count == 2 && !common.contains($0) && Borders.fr.localizedString(forLanguageCode: $0) != nil }
            .sorted { Borders.languageName($0).localizedCompare(Borders.languageName($1)) == .orderedAscending }
        return common + others
    }()

    private var shown: [String] {
        let base = Self.all.filter { !excluded.contains($0) }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return base }
        return base.filter { Borders.languageName($0).localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        List {
            Section {
                ForEach(shown, id: \.self) { code in
                    let on = selection.contains(code)
                    Button {
                        Haptics.tap()
                        if on { selection.removeAll { $0 == code } }
                        else if selection.count < limit { selection.append(code) }
                    } label: {
                        HStack {
                            Text(Borders.languageName(code)).foregroundStyle(.white)
                            Spacer()
                            if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(Nova.cyan) }
                        }
                    }
                    .disabled(!on && selection.count >= limit)
                    .listRowBackground(Color.white.opacity(0.04))
                }
            } footer: {
                Text("\(selection.count)/\(limit) sélectionnées").foregroundStyle(Nova.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.4))
        .searchable(text: $query, prompt: "Rechercher une langue")
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
    }
}
