import SwiftUI

/// Reset flow without a URL scheme: request e-mail → paste the link (or code) → choose a new password.
struct ForgotPasswordView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let initialEmail: String

    @State private var email = ""
    @State private var stage = 0
    @State private var linkOrCode = ""
    @State private var newPassword = ""
    @State private var confirm = ""
    @State private var loading = false
    @State private var error: String?
    @State private var info: String?

    var body: some View {
        NavigationStack {
            ZStack {
                NovaBackground(intensity: 0.7)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if stage == 0 {
                            Text("Mot de passe oublié").font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
                            Text("Saisissez votre adresse e-mail. Nous vous enverrons un lien pour choisir un nouveau mot de passe.")
                                .font(.subheadline).foregroundStyle(Nova.secondary)
                            NovaField(icon: "envelope", placeholder: "Adresse e-mail", text: $email, keyboard: .emailAddress, content: .emailAddress)
                            if let error { ErrorBanner(message: error) }
                            GradientButton(title: "Envoyer le lien", loading: loading, enabled: email.contains("@"), action: send)
                        } else {
                            Text("Nouveau mot de passe").font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
                            if let info { InfoBanner(message: info, icon: "envelope.badge.fill") }
                            Text("Ouvrez l'e-mail reçu, appuyez longuement sur le bouton du lien, choisissez « Copier le lien » puis collez-le ci-dessous. Vous pouvez aussi saisir le code s'il y en a un.")
                                .font(.subheadline).foregroundStyle(Nova.secondary)
                            HStack(spacing: 10) {
                                NovaField(icon: "link", placeholder: "Lien ou code reçu", text: $linkOrCode)
                                Button {
                                    if let s = UIPasteboard.general.string { linkOrCode = s }
                                } label: {
                                    Image(systemName: "doc.on.clipboard").frame(width: 54, height: 54).glass(27)
                                }
                                .accessibilityLabel("Coller")
                            }
                            NovaField(icon: "lock", placeholder: "Nouveau mot de passe", text: $newPassword, secure: true, content: .newPassword)
                            NovaField(icon: "lock.rotation", placeholder: "Confirmer", text: $confirm, secure: true, content: .newPassword)
                            Text("Au moins 8 caractères, avec des lettres et des chiffres.")
                                .font(.footnote).foregroundStyle(Nova.secondary).padding(.horizontal, 8)
                            if let error { ErrorBanner(message: error) }
                            GradientButton(title: "Changer le mot de passe", loading: loading, enabled: passwordValid && !linkOrCode.isEmpty, action: reset)
                            Button("Renvoyer l'e-mail") { send() }
                                .font(.subheadline).foregroundStyle(Nova.cyan)
                                .frame(maxWidth: .infinity)
                                .disabled(loading)
                        }
                    }
                    .padding(20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .novaNavBar()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .onAppear { if email.isEmpty { email = initialEmail } }
        .presentationBackground(Nova.bg)
    }

    private var passwordValid: Bool {
        newPassword.count >= 8 && newPassword.contains(where: \.isLetter) && newPassword.contains(where: \.isNumber) && newPassword == confirm
    }

    private func send() {
        error = nil
        loading = true
        Task {
            do {
                try await session.sendPasswordReset(email: email)
                info = "Si un compte existe pour \(email), un e-mail vient d'être envoyé."
                withAnimation { stage = 1 }
            } catch {
                self.error = friendlyMessage(error)
            }
            loading = false
        }
    }

    private func reset() {
        error = nil
        loading = true
        session.holdSignIn = true
        Task {
            do {
                try await session.verifyRecovery(email: email, linkOrCode: linkOrCode)
                try await session.updatePassword(newPassword)
                Haptics.success()
                dismiss()
                session.releaseHold()
            } catch {
                Haptics.error()
                self.error = friendlyMessage(error)
                // If the link worked but the password update failed, the user is still signed in safely.
                if session.userId == nil { session.holdSignIn = false }
            }
            loading = false
        }
    }
}

/// Shown after sign-up when Supabase requires e-mail confirmation.
struct EmailConfirmationView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let pending: PendingConfirmation

    @State private var loading = false
    @State private var resending = false
    @State private var error: String?
    @State private var info: String?
    @State private var code = ""

    private var codeDigits: String { code.filter(\.isNumber) }

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.7)
            VStack(spacing: 18) {
                Image(systemName: "envelope.open.badge.clock")
                    .font(.system(size: 54))
                    .foregroundStyle(Nova.gradient)
                    .symbolEffect(.pulse)
                    .padding(.top, 30)
                Text("Confirmez votre e-mail").font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                Text("Un e-mail a été envoyé à\n\(pending.email).\nSaisissez le code reçu, ou ouvrez le lien puis revenez ici.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Nova.secondary)
                NovaField(icon: "number", placeholder: "Code de confirmation", text: $code, keyboard: .numberPad, content: .oneTimeCode)
                if let info { InfoBanner(message: info) }
                if let error { ErrorBanner(message: error) }
                Spacer()
                GradientButton(title: codeDigits.count >= 6 ? "Valider le code" : "J'ai confirmé, me connecter", loading: loading) { confirmAndSignIn() }
                Button {
                    resend()
                } label: {
                    if resending { ProgressView().tint(Nova.cyan) } else { Text("Renvoyer l'e-mail") }
                }
                .foregroundStyle(Nova.cyan)
                .disabled(resending)
                Button("Plus tard") { dismiss() }
                    .foregroundStyle(Nova.secondary)
                    .padding(.bottom, 10)
            }
            .padding(24)
        }
        .presentationDetents([.large])
        .presentationBackground(Nova.bg)
    }

    private func confirmAndSignIn() {
        error = nil
        loading = true
        Task {
            do {
                if codeDigits.count >= 6 {
                    try await session.verifySignUpCode(email: pending.email, code: codeDigits)
                } else {
                    try await session.signIn(email: pending.email, password: pending.password)
                }
                Haptics.success()
                dismiss()
            } catch {
                self.error = friendlyMessage(error)
            }
            loading = false
        }
    }

    private func resend() {
        error = nil
        resending = true
        Task {
            do {
                try await session.resendConfirmation(email: pending.email)
                info = "Nouvel e-mail envoyé."
            } catch {
                self.error = friendlyMessage(error)
            }
            resending = false
        }
    }
}
