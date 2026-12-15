import SwiftUI
import AuthenticationServices
import Supabase

struct LoginView: View {
    @Environment(AppSession.self) private var session
    @State private var email = ""
    @State private var password = ""
    @State private var loading = false
    @State private var socialLoading: String?
    @State private var error: String?
    @State private var showSignUp = false
    @State private var showForgot = false
    @State private var pendingConfirmation: PendingConfirmation?
    @State private var apple = AppleSignInCoordinator()
    /// Google / Facebook are only shown once switched on server-side (a dead button is an App Review risk).
    @State private var enabledProviders: Set<String> = []
    @State private var remembered: [RememberedAccount] = []
    @State private var showForm = true
    @State private var quickLoading: UUID?
    @State private var toRemove: RememberedAccount?

    private var canSubmit: Bool { email.contains("@") && password.count >= 6 }

    var body: some View {
        ZStack {
            NovaBackground()
            ScrollView {
                VStack(spacing: 26) {
                    NovaLogo(markSize: 170)
                        .padding(.top, 24)

                    if !remembered.isEmpty { rememberedSection }

                    if showForm || remembered.isEmpty {
                    VStack(spacing: 14) {
                        Text("Bienvenue sur NovaMeet 👋")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.bottom, 4)
                        NovaField(icon: "envelope", placeholder: "Adresse e-mail", text: $email, keyboard: .emailAddress, content: .emailAddress)
                        NovaField(icon: "lock", placeholder: "Mot de passe", text: $password, secure: true, content: .password)
                            .onSubmit(submit)
                        HStack {
                            Spacer()
                            Button("Mot de passe oublié ?") { showForgot = true }
                                .font(.subheadline)
                                .foregroundStyle(Nova.secondary)
                        }
                        if let error {
                            ErrorBanner(message: error)
                        }
                        GradientButton(title: "Se connecter", loading: loading, enabled: canSubmit, action: submit)
                            .padding(.top, 4)
                    }
                    .padding(22)
                    .glass(28)
                    }

                    HStack(spacing: 14) {
                        Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
                        Text("Ou continuer avec").font(.subheadline).foregroundStyle(.white.opacity(0.8)).fixedSize()
                        Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
                    }

                    HStack(spacing: 12) {
                        socialButton("Apple", loadingKey: "apple") {
                            Image(systemName: "apple.logo").font(.system(size: 26)).foregroundStyle(.white)
                        } action: { signInApple() }
                        if enabledProviders.contains("google") {
                        socialButton("Google", loadingKey: "google") {
                            Text("G")
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                                .foregroundStyle(AngularGradient(colors: [.red, .yellow, .green, .blue, .red], center: .center))
                        } action: { oauth(.google, "google") }
                        }
                        if enabledProviders.contains("facebook") {
                        socialButton("Facebook", loadingKey: "facebook") {
                            Text("f")
                                .font(.system(size: 22, weight: .heavy))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Color(red: 0.09, green: 0.47, blue: 0.95), in: Circle())
                        } action: { oauth(.facebook, "facebook") }
                        }
                    }
                    .animation(.easeOut(duration: 0.25), value: enabledProviders)

                    HStack(spacing: 4) {
                        Text("Nouveau sur NovaMeet ?").foregroundStyle(.white)
                        Button("Créer un compte") { showSignUp = true }
                            .fontWeight(.bold)
                            .foregroundStyle(Color(red: 0.85, green: 0.3, blue: 1))
                    }
                    .font(.system(size: 16))

                    HStack(spacing: 18) {
                        Link("Aide", destination: NovaLinks.support)
                        Link("Confidentialité", destination: NovaLinks.privacyPolicy)
                        Link("Site officiel", destination: NovaLinks.website)
                    }
                    .font(.footnote)
                    .foregroundStyle(Nova.secondary)
                    .padding(.bottom, 24)
                }
                .padding(.horizontal, 20)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(.easeOut(duration: 0.2), value: error)
        .task {
            var on: Set<String> = []
            for name in ["google", "facebook"] where await session.providerEnabled(name) == true {
                on.insert(name)
            }
            enabledProviders = on
        }
        .onAppear {
            remembered = RememberedAccounts.list()
            showForm = remembered.isEmpty
        }
        .confirmationDialog("Retirer ce compte de cet appareil ?", isPresented: Binding(get: { toRemove != nil }, set: { if !$0 { toRemove = nil } }), titleVisibility: .visible) {
            Button("Retirer", role: .destructive) {
                if let a = toRemove {
                    Task {
                        let ok = await RememberedAccounts.revokeAndRemove(a)
                        remembered = RememberedAccounts.list(); showForm = remembered.isEmpty
                        if !ok { error = "Compte retiré de cet appareil. Sa session serveur n'a pas pu être révoquée : utilisez « Tout déconnecter » une fois connecté si nécessaire." }
                    }
                }
                toRemove = nil
            }
        } message: { Text("Face ID peut être demandé pour révoquer la session de ce compte. Vous devrez ressaisir votre mot de passe pour vous reconnecter.") }
        .fullScreenCover(isPresented: $showSignUp) {
            SignUpFlowView { confirmation in
                showSignUp = false
                if let confirmation { pendingConfirmation = confirmation }
            }
        }
        .sheet(isPresented: $showForgot) {
            ForgotPasswordView(initialEmail: email)
        }
        .sheet(item: $pendingConfirmation) { pending in
            EmailConfirmationView(pending: pending)
        }
    }

    private var rememberedSection: some View {
        VStack(spacing: 16) {
            Text("Reconnexion rapide").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    ForEach(remembered) { a in
                        VStack(spacing: 8) {
                            ZStack(alignment: .topTrailing) {
                                Button { quick(a) } label: {
                                    ZStack {
                                        Avatar(url: a.avatarURL.flatMap(URL.init(string:)), name: a.name, size: 84, ring: true)
                                        if quickLoading == a.id { ProgressView().tint(.white) }
                                    }
                                }
                                .buttonStyle(PressableStyle())
                                .disabled(quickLoading != nil)
                                Button { toRemove = a } label: {
                                    Image(systemName: "xmark.circle.fill").font(.system(size: 22))
                                        .foregroundStyle(.white, Color.black.opacity(0.6))
                                }
                                .accessibilityLabel("Retirer \(a.username) de cet appareil")
                            }
                            Text(a.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                            Text("@\(a.username)").font(.caption).foregroundStyle(Nova.secondary).lineLimit(1)
                            Button(a.hasTokens ? "Se reconnecter" : "Mot de passe") { quick(a) }
                                .font(.caption.weight(.bold)).foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(Nova.cyan.opacity(0.35), in: Capsule())
                        }
                        .frame(width: 130)
                    }
                }
                .padding(.horizontal, 4)
            }
            if let error { ErrorBanner(message: error) }
            Button(showForm ? "Masquer le formulaire" : "Se connecter à un autre compte") { withAnimation { showForm.toggle() } }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color(red: 0.85, green: 0.3, blue: 1))
        }
        .padding(18).glass(28)
    }

    private func quick(_ a: RememberedAccount) {
        error = nil
        guard a.hasTokens else { if let e = a.email { email = e }; showForm = true; return }
        quickLoading = a.id
        Task {
            do { try await session.quickSignIn(a); Haptics.success() }
            catch {
                Haptics.error(); self.error = friendlyMessage(error)
                if let e = a.email { email = e }
                remembered = RememberedAccounts.list(); showForm = true
            }
            quickLoading = nil
        }
    }

    private func socialButton<Icon: View>(_ title: String, loadingKey: String, @ViewBuilder icon: () -> Icon, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(spacing: 6) {
                if socialLoading == loadingKey {
                    ProgressView().tint(.white).frame(height: 28)
                } else {
                    icon().frame(height: 28)
                }
                Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 82)
            .glass(41)
        }
        .buttonStyle(PressableStyle())
        .disabled(socialLoading != nil)
        .accessibilityLabel("Continuer avec \(title)")
    }

    private func submit() {
        guard canSubmit, !loading else { return }
        error = nil
        loading = true
        Task {
            do {
                try await session.signIn(email: email, password: password)
                Haptics.success()
            } catch {
                Haptics.error()
                let message = friendlyMessage(error)
                self.error = message
                if message.contains("pas encore confirmée") {
                    pendingConfirmation = PendingConfirmation(email: email, password: password)
                }
            }
            loading = false
        }
    }

    private func oauth(_ provider: Provider, _ key: String) {
        error = nil
        socialLoading = key
        Task {
            do {
                try await session.signInWithOAuth(provider, name: key)
            } catch {
                self.error = friendlyMessage(error)
            }
            socialLoading = nil
        }
    }

    private func signInApple() {
        error = nil
        socialLoading = "apple"
        apple.start(session: session) { result in
            Task {
                do {
                    try await session.completeApple(result)
                } catch {
                    self.error = friendlyMessage(error)
                }
                socialLoading = nil
            }
        }
    }
}

struct PendingConfirmation: Identifiable {
    let id = UUID()
    let email: String
    let password: String
}

/// Drives the native Sign in with Apple sheet.
final class AppleSignInCoordinator: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var completion: ((Result<ASAuthorization, Error>) -> Void)?

    func start(session: AppSession, completion: @escaping (Result<ASAuthorization, Error>) -> Void) {
        self.completion = completion
        let request = ASAuthorizationAppleIDProvider().createRequest()
        session.prepareAppleRequest(request)
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        controller.performRequests()
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        MainActor.assumeIsolated { completion?(.success(authorization)) }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        MainActor.assumeIsolated { completion?(.failure(error)) }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            return scene?.keyWindow ?? ASPresentationAnchor()
        }
    }
}
