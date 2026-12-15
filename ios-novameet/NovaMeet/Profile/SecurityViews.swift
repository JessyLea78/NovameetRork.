import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Supabase
import CoreImage.CIFilterBuiltins

/// E-mail confirmation status and optional two-step verification (TOTP, any authenticator app).
/// Mandatory for OWNER (admin actions and official profiles need a TOTP-verified session).
struct SecurityView: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @State private var roles = RoleCenter.shared
    @State private var factors: [Factor] = []
    @State private var level = "aal1"
    @State private var loading = true
    @State private var enroll: AuthMFAEnrollResponse?
    @State private var verifyFactor: Factor?
    @State private var confirmRemove: Factor?
    @State private var resending = false

    private var verified: [Factor] { factors.filter { $0.status == .verified } }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    statusIcon(session.emailConfirmed ? "checkmark.seal.fill" : "envelope.badge.fill", session.emailConfirmed ? Nova.mint : Nova.amber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.email ?? "—").foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                        Text(session.emailConfirmed ? "Adresse confirmée" : "Adresse non confirmée")
                            .font(.caption).foregroundStyle(session.emailConfirmed ? Nova.mint : Nova.amber)
                    }
                }
                if !session.emailConfirmed {
                    Button {
                        resend()
                    } label: {
                        HStack {
                            Text("Renvoyer l'e-mail de confirmation").foregroundStyle(Nova.cyan)
                            if resending { Spacer(); ProgressView().tint(.white) }
                        }
                    }
                    .disabled(resending)
                }
            } header: { Text("Adresse e-mail") } footer: {
                Text(roles.isOwner
                     ? "La confirmation est obligatoire pour le compte OWNER et pour la certification."
                     : "La confirmation est facultative pour utiliser NovaMeet. Elle sera demandée pour la certification et aide à récupérer votre compte.")
            }

            Section {
                if loading {
                    HStack { ProgressView().tint(.white); Text("Chargement…").foregroundStyle(Nova.secondary) }
                } else if verified.isEmpty {
                    HStack(spacing: 12) {
                        statusIcon("lock.open.fill", roles.isOwner ? Nova.danger : Nova.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Désactivée").foregroundStyle(.white)
                            Text(roles.isOwner ? "Requise pour le Centre OWNER et les profils officiels" : "Facultative")
                                .font(.caption).foregroundStyle(roles.isOwner ? Nova.danger : Nova.secondary)
                        }
                    }
                    Button { start() } label: { Text("Activer la vérification en deux étapes").foregroundStyle(Nova.cyan) }
                } else {
                    ForEach(verified) { f in
                        HStack(spacing: 12) {
                            statusIcon("lock.shield.fill", Nova.mint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.friendlyName ?? "Application d'authentification").foregroundStyle(.white)
                                Text(level == "aal2" ? "Active · session vérifiée" : "Active · code requis pour cette session")
                                    .font(.caption).foregroundStyle(level == "aal2" ? Nova.mint : Nova.amber)
                            }
                        }
                        .swipeActions { Button("Retirer", role: .destructive) { confirmRemove = f } }
                    }
                    if level != "aal2", let f = verified.first {
                        Button { verifyFactor = f } label: { Text("Saisir un code pour cette session").foregroundStyle(Nova.cyan) }
                    }
                    if let f = verified.first {
                        Button(role: .destructive) { confirmRemove = f } label: { Text("Désactiver la 2FA").foregroundStyle(Nova.danger) }
                    }
                }
            } header: { Text("Vérification en deux étapes (2FA)") } footer: {
                Text("La double authentification requiert une application d'authentification gratuite, incluse dans iOS via Mots de passe d'Apple (ou Google Authenticator, Microsoft Authenticator…). Aucun SMS n'est envoyé. L'e-mail confirmé n'est pas une double authentification : c'est une vérification complémentaire, déjà exigée pour la certification.")
            }
            Color.clear.frame(height: 20).listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.5))
        .navigationTitle("Sécurité")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { await reload() }
        .refreshable { await reload() }
        .sheet(item: $enroll) { e in
            TOTPEnrollSheet(enroll: e) { Task { await reload() } }
        }
        .sheet(item: $verifyFactor) { f in
            TOTPCodeSheet(factorId: f.id) { Task { await reload() } }
        }
        .confirmationDialog("Désactiver la 2FA ?", isPresented: Binding(get: { confirmRemove != nil }, set: { if !$0 { confirmRemove = nil } }), titleVisibility: .visible) {
            Button("Désactiver", role: .destructive) { if let f = confirmRemove { remove(f) } }
        } message: {
            Text(roles.isOwner ? "Le Centre OWNER et les profils officiels ne seront plus accessibles tant que la 2FA n'est pas réactivée." : "Votre compte sera protégé uniquement par le mot de passe.")
        }
    }

    private func statusIcon(_ name: String, _ color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func reload() async {
        await roles.refresh(accountId: session.accountId)
        do {
            let list = try await Supa.auth.mfa.listFactors()
            factors = list.all.filter { $0.factorType == "totp" }
            level = await session.assuranceLevel()
        } catch {
            toast.error(error)
        }
        if let user = try? await Supa.auth.user() {
            session.emailConfirmed = user.emailConfirmedAt != nil
        }
        loading = false
    }

    private func start() {
        Task {
            do {
                // A half-finished enrolment blocks a new one: remove it first.
                for f in factors where f.status == .unverified {
                    _ = try? await Supa.auth.mfa.unenroll(params: MFAUnenrollParams(factorId: f.id))
                }
                enroll = try await Supa.auth.mfa.enroll(params: MFATotpEnrollParams(issuer: "NovaMeet", friendlyName: "NovaMeet \(Int(Date().timeIntervalSince1970) % 100000)"))
            } catch {
                toast.error(error)
            }
        }
    }

    private func remove(_ f: Factor) {
        Task {
            do {
                _ = try await Supa.auth.mfa.unenroll(params: MFAUnenrollParams(factorId: f.id))
                if session.userId != session.accountId, let id = session.accountId { try? await session.switchIdentity(to: id) }
                toast.show("Vérification en deux étapes désactivée.")
            } catch {
                toast.error(error)
            }
            await reload()
        }
    }

    private func resend() {
        guard let email = session.email else { return }
        resending = true
        Task {
            do {
                try await session.resendConfirmation(email: email)
                toast.show("E-mail de confirmation envoyé à \(email).")
            } catch {
                toast.error(error)
            }
            resending = false
        }
    }
}

extension AuthMFAEnrollResponse: @retroactive Identifiable {}

/// Shows the QR code and secret, then checks the first 6-digit code (which also raises the session to aal2).
struct TOTPEnrollSheet: View {
    let enroll: AuthMFAEnrollResponse
    var onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var loading = false
    @State private var error: String?
    @State private var manualSetup = false
    @State private var showSecret = false
    @State private var copied = false
    @State private var fallbackMessage: String?
    @State private var copyResetTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ZStack {
                NovaBackground(intensity: 0.6)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Activer la 2FA").font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
                        Text("La double authentification requiert une application d'authentification gratuite, incluse dans iOS via Mots de passe d'Apple. L'e-mail confirmé reste une vérification complémentaire, déjà exigée pour la certification : ce n'est pas un équivalent au TOTP.")
                            .font(.subheadline).foregroundStyle(Nova.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Choisissez comment ajouter NovaMeet à votre application d'authentification. La 2FA ne sera activée qu'après vérification du code à 6 chiffres.")
                            .font(.subheadline).foregroundStyle(Nova.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if let uri = enroll.totp?.uri {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Sur cet appareil").font(.headline).foregroundStyle(.white)
                                Text("Un seul téléphone suffit : touchez le bouton ci-dessous, iOS propose alors d'enregistrer NovaMeet dans Mots de passe d'Apple ou dans une autre application d'authentification installée (Google Authenticator, Microsoft Authenticator…).").font(.subheadline).foregroundStyle(Nova.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Button { configureOnThisDevice(uri) } label: {
                                    Label("Configurer sur cet appareil", systemImage: "iphone.and.arrow.forward")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity).frame(height: 48)
                                        .background(Nova.gradient, in: Capsule())
                                }
                                .buttonStyle(PressableStyle())
                            }
                            .padding(16).glass(18)
                        }

                        if let uri = enroll.totp?.uri {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Avec un autre appareil").font(.headline).foregroundStyle(.white)
                                Text("Scannez ce QR code avec votre application d'authentification depuis un autre appareil.")
                                    .font(.subheadline).foregroundStyle(Nova.secondary)
                                HStack {
                                    Spacer()
                                    if let img = QRCode.image(uri) {
                                        Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
                                            .frame(width: 200, height: 200).padding(14)
                                            .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                            .accessibilityLabel("QR code de configuration 2FA")
                                    }
                                    Spacer()
                                }
                            }
                            .padding(16).glass(18)
                        }

                        if let secret = enroll.totp?.secret {
                            VStack(alignment: .leading, spacing: 12) {
                                Button { withAnimation { manualSetup.toggle() } } label: {
                                    HStack {
                                        Text("Configurer manuellement").font(.headline).foregroundStyle(.white)
                                        Spacer()
                                        Image(systemName: manualSetup ? "chevron.up" : "chevron.down")
                                            .font(.caption.weight(.semibold)).foregroundStyle(Nova.secondary)
                                    }
                                }
                                if let fallbackMessage { InfoBanner(message: fallbackMessage) }
                                if manualSetup {
                                    Text("1. Ouvrez votre application d'authentification (Mots de passe d'Apple, Google Authenticator, Microsoft Authenticator…).\n2. Touchez « Ajouter un compte » (ou « + »).\n3. Choisissez la saisie manuelle d'une clé de configuration.\n4. Copiez la clé ci-dessous, collez-la, et nommez le compte « NovaMeet ».\n5. Revenez ici et saisissez le code à 6 chiffres affiché.")
                                        .font(.subheadline).foregroundStyle(Nova.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(showSecret ? groupedSecret(secret) : maskedSecret(secret))
                                        .font(.system(.footnote, design: .monospaced))
                                        .foregroundStyle(.white)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(12).glass(14)
                                        .accessibilityLabel(showSecret ? "Clé de configuration" : "Clé de configuration masquée")
                                    HStack(spacing: 16) {
                                        Button { showSecret.toggle() } label: {
                                            Label(showSecret ? "Masquer la clé" : "Afficher la clé", systemImage: showSecret ? "eye.slash" : "eye")
                                                .font(.footnote.weight(.semibold)).foregroundStyle(Nova.secondary)
                                        }
                                        Button { copySecret(secret) } label: {
                                            Label(copied ? "Clé copiée" : "Copier la clé de configuration", systemImage: copied ? "checkmark" : "doc.on.doc")
                                                .font(.footnote.weight(.semibold))
                                                .foregroundStyle(copied ? Nova.mint : Nova.cyan)
                                        }
                                    }
                                    Text("La clé copiée expire dans 2 minutes et reste sur cet appareil : ne la partagez avec personne.")
                                        .font(.caption).foregroundStyle(Nova.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(16).glass(18)
                        }

                        Text("Vérifier et activer").font(.headline).foregroundStyle(.white)
                        Text("Saisissez le code à 6 chiffres affiché dans votre application d'authentification. La 2FA ne sera activée qu'après vérification de ce code.")
                            .font(.subheadline).foregroundStyle(Nova.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        NovaField(icon: "number", placeholder: "Code à 6 chiffres", text: $code, keyboard: .numberPad, content: .oneTimeCode)
                        if let error { ErrorBanner(message: error) }
                        GradientButton(title: "Vérifier et activer", loading: loading, enabled: code.filter(\.isNumber).count == 6, action: verify)
                    }
                    .padding(20)
                }
            }
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Annuler") { cancel() } } }
            .novaNavBar()
        }
        .presentationBackground(Nova.bg)
        .interactiveDismissDisabled()
    }

    /// Opens the otpauth:// URI on this same phone (Apple Passwords, Google/Microsoft
    /// Authenticator, …). If no app handles it, falls back to manual setup.
    /// The URI and secret are never logged.
    private func configureOnThisDevice(_ uri: String) {
        guard let url = URL(string: uri) else { showManualFallback(); return }
        UIApplication.shared.open(url, options: [:]) { success in
            guard !success else { return }
            Task { @MainActor in showManualFallback() }
        }
    }

    private func showManualFallback() {
        manualSetup = true
        showSecret = true
        fallbackMessage = "Aucune application d'authentification n'a pu être ouverte sur cet appareil. Configurez NovaMeet manuellement ci-dessous."
    }

    private func copySecret(_ secret: String) {
        UIPasteboard.general.setItems(
            [[UTType.plainText.identifier: secret]],
            options: [.expirationDate: Date().addingTimeInterval(120), .localOnly: true]
        )
        copied = true
        Haptics.success()
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            copied = false
        }
    }

    /// Display-only grouping by 4; the copied value stays the raw secret.
    private func groupedSecret(_ secret: String) -> String {
        let clean = secret.filter { !$0.isWhitespace }
        var groups: [String] = []
        var index = clean.startIndex
        while index < clean.endIndex {
            let end = clean.index(index, offsetBy: 4, limitedBy: clean.endIndex) ?? clean.endIndex
            groups.append(String(clean[index..<end]))
            index = end
        }
        return groups.joined(separator: " ")
    }

    private func maskedSecret(_ secret: String) -> String {
        String(groupedSecret(secret).map { $0 == " " ? " " : "•" })
    }

    private func verify() {
        error = nil
        loading = true
        Task {
            do {
                _ = try await Supa.auth.mfa.challengeAndVerify(params: MFAChallengeAndVerifyParams(factorId: enroll.id, code: code.filter(\.isNumber)))
                Haptics.success()
                onDone()
                dismiss()
            } catch {
                Haptics.error()
                self.error = friendlyMessage(error)
            }
            loading = false
        }
    }

    private func cancel() {
        Task {
            _ = try? await Supa.auth.mfa.unenroll(params: MFAUnenrollParams(factorId: enroll.id))
            onDone()
            dismiss()
        }
    }
}

/// Asks the current 6-digit code to raise this session to aal2.
struct TOTPCodeSheet: View {
    let factorId: String
    var onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ZStack {
                NovaBackground(intensity: 0.6)
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "lock.shield.fill").font(.system(size: 40)).foregroundStyle(Nova.mint)
                    Text("Code de vérification").font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                    Text("Ouvrez votre application d'authentification et saisissez le code NovaMeet à 6 chiffres.")
                        .font(.subheadline).foregroundStyle(Nova.secondary)
                    NovaField(icon: "number", placeholder: "Code à 6 chiffres", text: $code, keyboard: .numberPad, content: .oneTimeCode)
                    if let error { ErrorBanner(message: error) }
                    GradientButton(title: "Valider", loading: loading, enabled: code.filter(\.isNumber).count == 6, action: verify)
                    Spacer()
                }
                .padding(20)
            }
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Annuler") { dismiss() } } }
            .novaNavBar()
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Nova.bg)
    }

    private func verify() {
        error = nil
        loading = true
        Task {
            do {
                _ = try await Supa.auth.mfa.challengeAndVerify(params: MFAChallengeAndVerifyParams(factorId: factorId, code: code.filter(\.isNumber)))
                Haptics.success()
                onDone()
                dismiss()
            } catch {
                Haptics.error()
                self.error = friendlyMessage(error)
            }
            loading = false
        }
    }
}

enum QRCode {
    /// Crisp QR code generated on the device (Core Image, nothing sent anywhere).
    static func image(_ text: String, scale: CGFloat = 10) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Opened by a password-reset link: the session is already open, the user chooses the new password.
struct NewPasswordSheet: View {
    @Environment(AppSession.self) private var session
    @State private var password = ""
    @State private var confirm = ""
    @State private var loading = false
    @State private var error: String?

    private var valid: Bool {
        password.count >= 8 && password.contains(where: \.isLetter) && password.contains(where: \.isNumber) && password == confirm
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NovaBackground(intensity: 0.7)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Nouveau mot de passe").font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
                        Text("Le lien est valide. Choisissez votre nouveau mot de passe.").font(.subheadline).foregroundStyle(Nova.secondary)
                        NovaField(icon: "lock", placeholder: "Nouveau mot de passe", text: $password, secure: true, content: .newPassword)
                        NovaField(icon: "lock.rotation", placeholder: "Confirmer", text: $confirm, secure: true, content: .newPassword)
                        Text("Au moins 8 caractères, avec des lettres et des chiffres.").font(.footnote).foregroundStyle(Nova.secondary).padding(.horizontal, 8)
                        if let error { ErrorBanner(message: error) }
                        GradientButton(title: "Enregistrer", loading: loading, enabled: valid, action: save)
                        Button("Annuler") { cancel() }
                            .font(.subheadline).foregroundStyle(Nova.secondary).frame(maxWidth: .infinity)
                    }
                    .padding(20)
                }
            }
            .novaNavBar()
        }
        .presentationBackground(Nova.bg)
    }

    private func save() {
        error = nil
        loading = true
        Task {
            do {
                try await session.updatePassword(password)
                Haptics.success()
                session.releaseHold()
                session.authNotice = "Mot de passe modifié."
            } catch {
                Haptics.error()
                self.error = friendlyMessage(error)
            }
            loading = false
        }
    }

    /// Leaving without a new password signs out: a reset link must not become a silent sign-in.
    private func cancel() {
        Task {
            try? await session.signOut()
            session.releaseHold()
        }
    }
}

/// Instagram-style account switcher: the account itself plus the official profiles it manages (OWNER only).
struct IdentitySwitcherSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var items: [AppSession.Identity] = []
    @State private var loading = true
    @State private var error: String?
    @State private var needCode: Factor?
    @State private var needEnroll = false
    @State private var pending: UUID?
    @State private var switching: UUID?

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    HStack { ProgressView().tint(.white); Text("Chargement…").foregroundStyle(Nova.secondary) }
                }
                ForEach(items) { item in
                    Button { pick(item.id) } label: {
                        HStack(spacing: 12) {
                            AsyncImage(url: item.avatar_url.flatMap(URL.init(string:))) { img in
                                img.resizable().scaledToFill()
                            } placeholder: { Circle().fill(Nova.surface) }
                            .frame(width: 46, height: 46).clipShape(Circle())
                            .overlay(Circle().strokeBorder(item.id == session.userId ? AnyShapeStyle(Nova.gradient) : AnyShapeStyle(Color.white.opacity(0.1)), lineWidth: 2))
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text("@\(item.username)").font(.headline).foregroundStyle(.white)
                                    if item.is_editorial == true {
                                        Image(systemName: "checkmark.seal.fill").font(.caption).foregroundStyle(Nova.cyan)
                                    }
                                }
                                Text(item.is_editorial == true ? (item.display_name ?? "Profil officiel") : "Mon compte")
                                    .font(.caption).foregroundStyle(Nova.secondary).lineLimit(1)
                            }
                            Spacer()
                            if let unread = item.unread, unread > 0 {
                                Text("\(min(unread, 99))").font(.caption2.bold()).foregroundStyle(.white)
                                    .padding(.horizontal, 7).padding(.vertical, 3).background(Nova.pink, in: Capsule())
                            }
                            if switching == item.id { ProgressView().tint(.white) }
                            else if item.id == session.userId { Image(systemName: "checkmark.circle.fill").foregroundStyle(Nova.cyan) }
                        }
                    }
                    .listRowBackground(Nova.surface.opacity(0.6))
                }
                if let error { ErrorBanner(message: error).listRowBackground(Color.clear) }
                if items.count > 1 {
                    Text("Les profils officiels publient avec leur propre nom. Appels, jeux et messagerie en direct restent sur votre compte.")
                        .font(.footnote).foregroundStyle(Nova.secondary).listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Nova.bg)
            .navigationTitle("Changer de profil")
            .navigationBarTitleDisplayMode(.inline)
            .novaNavBar()
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fermer") { dismiss() } } }
            .task { await load() }
            .sheet(item: $needCode) { f in
                TOTPCodeSheet(factorId: f.id) { if let p = pending { pick(p) } }
            }
            .sheet(isPresented: $needEnroll) {
                NavigationStack { SecurityView() }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Nova.bg)
    }

    private func load() async {
        do {
            items = try await session.identities()
        } catch {
            self.error = friendlyMessage(error)
        }
        loading = false
    }

    private func pick(_ id: UUID) {
        guard id != session.userId else { dismiss(); return }
        error = nil
        Task {
            if id != session.accountId, await session.assuranceLevel() != "aal2" {
                pending = id
                let factors = (try? await Supa.auth.mfa.listFactors())?.totp ?? []
                if let f = factors.first { needCode = f } else {
                    error = "Activez d'abord la vérification en deux étapes (Paramètres › Sécurité)."
                    needEnroll = true
                }
                return
            }
            switching = id
            do {
                try await session.switchIdentity(to: id)
                Haptics.success()
                dismiss()
            } catch {
                self.error = friendlyMessage(error)
            }
            switching = nil
        }
    }
}
