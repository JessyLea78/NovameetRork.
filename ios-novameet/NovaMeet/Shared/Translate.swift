import SwiftUI
import Translation

/// "Traduire" link shown under text written in another language than the phone's.
/// Uses Apple's on-device Translation framework: free, private, works offline once languages are downloaded.
struct TranslateLink: View {
    let text: String
    var always = false
    @State private var show = false

    var body: some View {
        if always || Borders.needsTranslation(text) {
            Button {
                Haptics.tap()
                show = true
            } label: {
                Label(languageHint, systemImage: "translate")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Nova.cyan)
            }
            .buttonStyle(.plain)
            .translationPresentation(isPresented: $show, text: text)
            .accessibilityHint("Traduit sur l'iPhone, sans envoyer le texte à NovaMeet")
        }
    }

    private var languageHint: String {
        if let lang = Borders.foreignLanguage(text) {
            return "Traduire (\(Borders.languageName(lang)))"
        }
        return "Traduire"
    }
}

/// Lets any view open the system translation card for a given text (used by context menus).
struct TranslationTrigger: ViewModifier {
    @Binding var text: String?
    func body(content: Content) -> some View {
        content.translationPresentation(
            isPresented: Binding(get: { text != nil }, set: { if !$0 { text = nil } }),
            text: text ?? ""
        )
    }
}

extension View {
    func translationCard(for text: Binding<String?>) -> some View { modifier(TranslationTrigger(text: text)) }
}
