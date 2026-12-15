import SwiftUI
import PhotosUI

/// 4-step sign-up: identity → credentials → birth date & photo → location & terms.
struct SignUpFlowView: View {
    @Environment(AppSession.self) private var session
    let onFinish: (PendingConfirmation?) -> Void

    @State private var step = 0
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var username = ""
    @State private var usernameState: UsernameState = .idle
    @State private var email = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var birthDate = Calendar.current.date(byAdding: .year, value: -20, to: Date()) ?? Date()
    @State private var avatarItem: PhotosPickerItem?
    @State private var avatar: UIImage?
    @State private var country = Locale.current.region?.identifier ?? "FR"
    @State private var city = ""
    @State private var language = Locale.current.language.languageCode?.identifier ?? "fr"
    @State private var acceptedTerms = false
    @State private var loading = false
    @State private var error: String?
    @State private var showLegal: LegalDoc?

    enum UsernameState: Equatable { case idle, checking, available, taken, invalid, failed(String) }

    private let timezone = TimeZone.current.identifier
    private static let minAge = 16

    var body: some View {
        NavigationStack {
            ZStack {
                NovaBackground(intensity: 0.8)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        progress
                        Group {
                            switch step {
                            case 0: identityStep
                            case 1: credentialsStep
                            case 2: birthStep
                            default: locationStep
                            }
                        }
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                        if let error { ErrorBanner(message: error) }
                        GradientButton(title: step == 3 ? "Créer mon compte" : "Continuer", loading: loading, enabled: stepValid, action: next)
                    }
                    .padding(20)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Créer un compte")
            .navigationBarTitleDisplayMode(.inline)
            .novaNavBar()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if step == 0 { onFinish(nil) } else { withAnimation { step -= 1; error = nil } }
                    } label: {
                        Image(systemName: step == 0 ? "xmark" : "chevron.left")
                    }
                    .accessibilityLabel(step == 0 ? "Fermer" : "Retour")
                }
            }
            .sheet(item: $showLegal) { doc in
                NavigationStack { LegalView(doc: doc) }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: step)
        .animation(.easeOut(duration: 0.2), value: error)
        .onChange(of: avatarItem) { _, item in
            guard let item else { return }
            Task { avatar = try? await item.loadUIImage() }
        }
        .task(id: username) { await checkUsername() }
    }

    // MARK: Steps

    private var progress: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(0..<4) { i in
                    Capsule()
                        .fill(i <= step ? AnyShapeStyle(Nova.gradient) : AnyShapeStyle(Color.white.opacity(0.12)))
                        .frame(height: 5)
                }
            }
            Text("Étape \(step + 1) sur 4").font(.footnote).foregroundStyle(Nova.secondary)
        }
    }

    private func header(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
            Text(subtitle).font(.subheadline).foregroundStyle(Nova.secondary)
        }
    }

    private var identityStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("Qui êtes-vous ?", "Votre nom et votre pseudo seront visibles sur votre profil.")
            NovaField(icon: "person", placeholder: "Prénom", text: $firstName, content: .givenName, capitalization: .words)
            NovaField(icon: "person.text.rectangle", placeholder: "Nom", text: $lastName, content: .familyName, capitalization: .words)
            NovaField(icon: "at", placeholder: "Nom d'utilisateur", text: $username, content: .username)
                .onChange(of: username) { _, v in
                    let cleaned = v.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" }
                    if cleaned != v { username = cleaned }
                }
            usernameHint
        }
    }

    @ViewBuilder
    private var usernameHint: some View {
        HStack(spacing: 6) {
            switch usernameState {
            case .idle:
                Text("3 à 30 caractères : lettres minuscules, chiffres, point ou tiret bas.").foregroundStyle(Nova.secondary)
            case .checking:
                ProgressView().controlSize(.mini).tint(Nova.secondary)
                Text("Vérification…").foregroundStyle(Nova.secondary)
            case .available:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("@\(username) est disponible").foregroundStyle(.green)
            case .taken:
                Image(systemName: "xmark.circle.fill").foregroundStyle(Nova.danger)
                Text("Ce nom d'utilisateur est déjà pris").foregroundStyle(Nova.danger)
            case .invalid:
                Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                Text("Format invalide (3 à 30 caractères : a-z, 0-9, . et _)").foregroundStyle(.orange)
            case .failed(let msg):
                Image(systemName: "wifi.exclamationmark").foregroundStyle(.orange)
                Text(msg).foregroundStyle(.orange)
            }
        }
        .font(.footnote)
        .padding(.horizontal, 8)
    }

    private var credentialsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("Vos identifiants", "Vous recevrez un e-mail pour confirmer votre adresse.")
            NovaField(icon: "envelope", placeholder: "Adresse e-mail", text: $email, keyboard: .emailAddress, content: .emailAddress)
            NovaField(icon: "lock", placeholder: "Mot de passe", text: $password, secure: true, content: .newPassword)
            NovaField(icon: "lock.rotation", placeholder: "Confirmer le mot de passe", text: $confirm, secure: true, content: .newPassword)
            VStack(alignment: .leading, spacing: 6) {
                rule("Au moins 8 caractères", password.count >= 8)
                rule("Contient des lettres et des chiffres", password.contains(where: \.isLetter) && password.contains(where: \.isNumber))
                rule("Les deux mots de passe correspondent", !confirm.isEmpty && password == confirm)
            }
            .padding(.horizontal, 8)
        }
    }

    private func rule(_ text: String, _ ok: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(ok ? .green : Nova.secondary)
            Text(text).foregroundStyle(ok ? .white : Nova.secondary)
        }
        .font(.footnote)
    }

    private var birthStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            header("Date de naissance & photo", "NovaMeet est réservé aux personnes de \(Self.minAge) ans et plus. Votre date de naissance reste privée.")
            DatePicker("Date de naissance", selection: $birthDate, in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "fr_FR"))
                .frame(maxWidth: .infinity)
                .glass(20)
            if age < Self.minAge {
                Text("Vous devez avoir au moins \(Self.minAge) ans pour créer un compte.")
                    .font(.footnote).foregroundStyle(Nova.danger)
            }
            HStack(spacing: 16) {
                ZStack {
                    if let avatar {
                        Image(uiImage: avatar).resizable().scaledToFill()
                    } else {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.system(size: 34))
                            .foregroundStyle(Nova.gradient)
                    }
                }
                .frame(width: 84, height: 84)
                .background(Color.white.opacity(0.06))
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Nova.ringGradient, lineWidth: 2))
                VStack(alignment: .leading, spacing: 8) {
                    Text("Photo de profil").font(.headline).foregroundStyle(.white)
                    Text("Facultatif — modifiable plus tard.").font(.footnote).foregroundStyle(Nova.secondary)
                    PhotosPicker(selection: $avatarItem, matching: .images) {
                        Text(avatar == nil ? "Choisir une photo" : "Changer")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .glass(18)
                    }
                }
            }
        }
    }

    private var locationStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            header("Où êtes-vous ?", "Choisis une seule fois à l'inscription. Le fuseau horaire est détecté automatiquement.")
            Menu {
                Picker("Pays", selection: $country) {
                    ForEach(Self.countries, id: \.code) { c in Text(c.name).tag(c.code) }
                }
            } label: {
                pickerRow(icon: "globe.europe.africa", title: "Pays", value: Self.countryName(country))
            }
            NovaField(icon: "building.2", placeholder: "Ville", text: $city, content: .addressCity, capitalization: .words)
            Menu {
                Picker("Langue", selection: $language) {
                    ForEach(Self.languages, id: \.code) { l in Text(l.name).tag(l.code) }
                }
            } label: {
                pickerRow(icon: "character.bubble", title: "Langue", value: Self.languages.first { $0.code == language }?.name ?? language)
            }
            pickerRow(icon: "clock", title: "Fuseau horaire", value: timezone, chevron: false)
            Button {
                acceptedTerms.toggle()
                Haptics.soft()
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: acceptedTerms ? "checkmark.square.fill" : "square")
                        .font(.system(size: 22))
                        .foregroundStyle(acceptedTerms ? AnyShapeStyle(Nova.gradient) : AnyShapeStyle(Nova.secondary))
                    Text("J'accepte les conditions d'utilisation et la politique de confidentialité. Je m'engage à ne publier aucun contenu abusif ou illégal.")
                        .font(.footnote).foregroundStyle(.white).multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(.plain)
            HStack(spacing: 18) {
                Button("Conditions d'utilisation") { showLegal = .terms }
                Button("Confidentialité") { showLegal = .privacy }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Nova.cyan)
            .padding(.leading, 32)
        }
    }

    private func pickerRow(icon: String, title: String, value: String, chevron: Bool = true) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(.white.opacity(0.85)).frame(width: 24)
            Text(title).foregroundStyle(Nova.secondary)
            Spacer()
            Text(value).foregroundStyle(.white).lineLimit(1)
            if chevron { Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Nova.secondary) }
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(Color.white.opacity(0.05), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    // MARK: Logic

    private var age: Int {
        Calendar.current.dateComponents([.year], from: birthDate, to: Date()).year ?? 0
    }

    private var stepValid: Bool {
        switch step {
        case 0:
            return !firstName.trimmingCharacters(in: .whitespaces).isEmpty
                && !lastName.trimmingCharacters(in: .whitespaces).isEmpty
                && usernameState == .available
        case 1:
            let emailOK = email.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil
            return emailOK && password.count >= 8 && password.contains(where: \.isLetter)
                && password.contains(where: \.isNumber) && password == confirm
        case 2:
            return age >= Self.minAge
        default:
            return !city.trimmingCharacters(in: .whitespaces).isEmpty && acceptedTerms
        }
    }

    private func checkUsername() async {
        let u = username
        guard !u.isEmpty else { usernameState = .idle; return }
        guard u.range(of: "^[a-z0-9._]{3,30}$", options: .regularExpression) != nil else { usernameState = .invalid; return }
        usernameState = .checking
        try? await Task.sleep(for: .milliseconds(450))
        if Task.isCancelled { return }
        do {
            let ok = try await session.usernameAvailable(u)
            if u == username { usernameState = ok ? .available : .taken }
        } catch {
            if !Task.isCancelled { usernameState = .failed(friendlyMessage(error)) }
        }
    }

    private func next() {
        error = nil
        guard step == 3 else {
            withAnimation { step += 1 }
            return
        }
        loading = true
        Task {
            do {
                if let avatar { PendingAvatar.save(avatar) }
                let active = try await session.signUp(.init(
                    firstName: firstName.trimmingCharacters(in: .whitespaces),
                    lastName: lastName.trimmingCharacters(in: .whitespaces),
                    username: username,
                    email: email,
                    password: password,
                    birthDate: birthDate,
                    country: country,
                    city: city.trimmingCharacters(in: .whitespaces),
                    language: language,
                    timezone: timezone
                ))
                Haptics.success()
                onFinish(active ? nil : PendingConfirmation(email: email, password: password))
            } catch {
                Haptics.error()
                PendingAvatar.clear()
                self.error = friendlyMessage(error)
            }
            loading = false
        }
    }

    // MARK: Data

    struct Option { let code: String; let name: String }

    static func countryName(_ code: String) -> String {
        Locale(identifier: "fr_FR").localizedString(forRegionCode: code) ?? code
    }

    static let countries: [Option] = Locale.Region.isoRegions
        .filter { $0.identifier.count == 2 && Int($0.identifier) == nil }
        .map { Option(code: $0.identifier, name: countryName($0.identifier)) }
        .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }

    static let languages: [Option] = [
        "fr", "en", "es", "de", "it", "pt", "ar", "nl", "tr", "ru", "pl", "ro", "zh", "ja", "ko", "hi", "wo", "ln", "sw",
    ].map { Option(code: $0, name: (Locale(identifier: "fr_FR").localizedString(forLanguageCode: $0) ?? $0).capitalized) }
}

extension LegalDoc: Identifiable { var id: String { rawValue } }
