import Foundation
import Observation
import Supabase
import AuthenticationServices
import CryptoKit

/// Owns the authenticated state of the app. Every state change comes from Supabase; nothing is faked.
@Observable
final class AppSession {
    enum Phase: Equatable {
        case loading
        case signedOut
        case signedIn
        case misconfigured
    }

    var phase: Phase = .loading
    /// Active identity: the account itself or an official profile it manages (OWNER only).
    var userId: UUID?
    /// The real signed-in account (calls, presence, push, security settings).
    var accountId: UUID?
    /// True when the session came from a password-reset link: the app asks for a new password first.
    var recoveryPending = false
    /// Result of an e-mail link opened in the app (confirmation, reset, error), shown once.
    var authNotice: String?
    /// Non-auth link received before the main screen was ready (post, invitation).
    var pendingLink: URL?
    /// Whether the e-mail of the account is confirmed.
    var emailConfirmed = false
    var email: String?
    var profile: Profile?
    var profileError: String?
    /// While true (password recovery in progress) a new session does not switch the UI to the app yet.
    var holdSignIn = false

    private var listenTask: Task<Void, Never>?

    init() {
        guard Supa.isConfigured else {
            phase = .misconfigured
            return
        }
        listenTask = Task { [weak self] in
            for await (event, session) in Supa.auth.authStateChanges {
                guard let self else { return }
                await self.handle(event: event, session: session)
            }
        }
    }

    private func handle(event: AuthChangeEvent, session: Session?) async {
        switch event {
        case .initialSession, .signedIn, .tokenRefreshed, .userUpdated:
            if let session, !session.isExpired || event != .initialSession {
                let changedUser = accountId != session.user.id
                if changedUser { Supa.act(as: nil) }
                accountId = session.user.id
                userId = Supa.actingId ?? session.user.id
                email = session.user.email
                emailConfirmed = session.user.emailConfirmedAt != nil
                if changedUser || profile == nil { await loadProfile() }
                if !holdSignIn { phase = .signedIn }
            } else if let session, session.isExpired {
                // Expired local session: try one refresh before showing the login screen.
                do {
                    _ = try await Supa.auth.refreshSession()
                } catch {
                    clearLocal()
                }
            } else {
                clearLocal()
            }
        case .signedOut, .userDeleted:
            clearLocal()
        default:
            break
        }
    }

    func clearLocal() {
        Supa.act(as: nil)
        userId = nil
        accountId = nil
        recoveryPending = false
        emailConfirmed = false
        email = nil
        profile = nil
        phase = .signedOut
    }

    func loadProfile() async {
        guard let userId else { return }
        do {
            let rows: [Profile] = try await Supa.client.from("profiles")
                .select()
                .eq("id", value: userId.uuidString)
                .limit(1)
                .execute()
                .value
            profile = rows.first
            profileError = rows.isEmpty ? "Profil introuvable." : nil
            await PendingAvatar.uploadIfNeeded(session: self)
            await settleReferral()
        } catch {
            print("[NovaMeet] loadProfile failed: \(error)")
            profileError = friendlyMessage(error)
        }
    }

    /// Point d'entrée unique : après chaque chargement de profil réussi, on tente
    /// d'enregistrer un éventuel code de parrainage capté par lien.
    private func settleReferral() async {
        _ = await applyPendingReferralIfNeeded()
    }

    // MARK: - Email / password

    func signIn(email: String, password: String) async throws {
        _ = try await Supa.auth.signIn(email: email.trimmingCharacters(in: .whitespaces).lowercased(), password: password)
    }

    struct SignUpInput {
        var firstName: String
        var lastName: String
        var username: String
        var email: String
        var password: String
        var birthDate: Date
        var country: String
        var city: String
        var language: String
        var timezone: String
    }

    /// Returns true when the account is immediately active, false when the e-mail must be confirmed first.
    func signUp(_ input: SignUpInput) async throws -> Bool {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let response = try await Supa.auth.signUp(
            email: input.email.trimmingCharacters(in: .whitespaces).lowercased(),
            password: input.password,
            data: [
                "first_name": .string(input.firstName),
                "last_name": .string(input.lastName),
                "username": .string(input.username.lowercased()),
                "birth_date": .string(df.string(from: input.birthDate)),
                "country": .string(input.country),
                "city": .string(input.city),
                "language": .string(input.language),
                "timezone": .string(input.timezone),
            ],
            redirectTo: Supa.emailRedirect("signup")
        )
        if case .session = response { return true }
        return false
    }

    func resendConfirmation(email: String) async throws {
        try await Supa.auth.resend(email: email.lowercased(), type: .signup, emailRedirectTo: Supa.emailRedirect("signup"))
    }

    /// Confirms the sign-up with the numeric code shown in the e-mail; opens a session on success.
    func verifySignUpCode(email: String, code: String) async throws {
        try await Supa.auth.verifyOTP(email: email.lowercased(), token: code, type: .signup)
    }

    func usernameAvailable(_ candidate: String) async throws -> Bool {
        try await Supa.client.rpc("username_available", params: UsernameParams(candidate: candidate.lowercased()))
            .execute()
            .value
    }

    // MARK: - Password recovery

    func sendPasswordReset(email: String) async throws {
        try await Supa.auth.resetPasswordForEmail(email.trimmingCharacters(in: .whitespaces).lowercased(), redirectTo: Supa.emailRedirect("recovery"))
    }

    /// Accepts either the full link from the reset e-mail or a numeric code.
    func verifyRecovery(email: String, linkOrCode: String) async throws {
        let input = linkOrCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if let comps = URLComponents(string: input), let token = comps.queryItems?.first(where: { $0.name == "token" })?.value {
            try await Supa.auth.verifyOTP(tokenHash: token, type: .recovery)
        } else {
            try await Supa.auth.verifyOTP(email: email.lowercased(), token: input, type: .recovery)
        }
    }

    func updatePassword(_ newPassword: String) async throws {
        _ = try await Supa.auth.update(user: UserAttributes(password: newPassword))
    }

    func releaseHold() {
        holdSignIn = false
        recoveryPending = false
        if userId != nil { phase = .signedIn }
    }

    // MARK: - E-mail links

    /// Opens the session carried by an e-mail link (confirmation, password reset, e-mail change) or OAuth callback.
    func handleAuthCallback(_ url: URL) async {
        let items = (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            + (URLComponents(string: "x://x?" + (url.fragment ?? ""))?.queryItems ?? [])
        let flow = items.first(where: { $0.name == "flow" })?.value ?? items.first(where: { $0.name == "type" })?.value
        if let desc = items.first(where: { $0.name == "error_description" })?.value {
            authNotice = friendlyMessage(NovaError(desc.replacingOccurrences(of: "+", with: " ")))
            return
        }
        let hasToken = items.contains { ["code", "access_token", "token_hash"].contains($0.name) }
        guard hasToken else {
            // The web page already verified the address (link opened in another browser).
            if flow == "signup" || flow == "email_change" {
                authNotice = "Adresse e-mail confirmée. Connectez-vous pour continuer."
                if accountId != nil { _ = try? await Supa.auth.refreshSession() }
            }
            return
        }
        let isRecovery = flow == "recovery"
        if isRecovery { holdSignIn = true }
        do {
            _ = try await Supa.auth.session(from: url)
            if isRecovery {
                recoveryPending = true
            } else if flow == "signup" {
                authNotice = "Adresse e-mail confirmée. Bienvenue sur NovaMeet !"
            } else if flow == "email_change" {
                authNotice = "Nouvelle adresse e-mail confirmée."
            }
        } catch {
            if isRecovery { holdSignIn = false }
            authNotice = friendlyMessage(error)
        }
    }

    // MARK: - Managed identities (OWNER only, checked again by the server)

    nonisolated struct Identity: Decodable, Identifiable, Hashable, Sendable {
        let id: UUID
        let username: String
        let display_name: String?
        let avatar_url: String?
        let is_editorial: Bool?
        let unread: Int?
    }

    func identities() async throws -> [Identity] {
        try await Supa.base.rpc("my_identities").execute().value
    }

    /// Current assurance level of the session ("aal1" or "aal2").
    func assuranceLevel() async -> String {
        (try? await Supa.auth.mfa.getAuthenticatorAssuranceLevel().currentLevel) ?? "aal1"
    }

    // MARK: - Founder invitation links (deferred until the recipient is signed in)

    private static let pendingFounderInviteKey = "novameet.pendingFounderInvite"

    var pendingFounderInvite: String? {
        get { UserDefaults.standard.string(forKey: Self.pendingFounderInviteKey) }
        set {
            if let newValue, !newValue.isEmpty {
                UserDefaults.standard.set(newValue, forKey: Self.pendingFounderInviteKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.pendingFounderInviteKey)
            }
        }
    }

    func stageFounderInvite(_ code: String) {
        let clean = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count == 64 ? NovaLinks.isLongInviteToken(clean) : NovaLinks.isShortCode(clean) else { return }
        pendingFounderInvite = clean
    }

    func clearFounderInvite() { pendingFounderInvite = nil }

    // MARK: - Parrainage (attribution réelle, côté serveur)

    private static let pendingReferralKey = "novameet.pendingReferral"
    private static let referralDonePrefix = "novameet.referralDone."
    /// Empêche deux tentatives simultanées (lien ouvert pendant le chargement du profil).
    /// Sans risque côté données, mais évite un message « déjà enregistré » trompeur.
    @ObservationIgnored private var referralInFlight = false

    /// Code de parrainage capté par un lien, en attente d'être appliqué au compte.
    var pendingReferral: String? {
        get { UserDefaults.standard.string(forKey: Self.pendingReferralKey) }
        set {
            if let newValue, !newValue.isEmpty {
                UserDefaults.standard.set(newValue, forKey: Self.pendingReferralKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.pendingReferralKey)
            }
        }
    }

    /// Mémorise le code reçu par lien : il sera enregistré juste après la connexion
    /// ou l'inscription, par `register_referral_by_username` (le serveur vérifie tout :
    /// pas d'auto-parrainage, compte de moins de 2 jours, un seul parrainage).
    func stageReferral(_ code: String) {
        let clean = code.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        pendingReferral = clean
    }

    /// Applique le code mémorisé une seule fois par compte. Renvoie le message à afficher.
    @discardableResult
    func applyPendingReferralIfNeeded() async -> (text: String, isError: Bool)? {
        guard let accountId, let code = pendingReferral else { return nil }
        let doneKey = Self.referralDonePrefix + accountId.uuidString.lowercased()
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return nil }
        guard !referralInFlight else { return nil }
        referralInFlight = true
        defer { referralInFlight = false }
        do {
            let outcome = try await FoundersAPI.registerReferral(username: code)
            pendingReferral = nil
            UserDefaults.standard.set(true, forKey: doneKey)
            return FoundersAPI.referralMessage(ok: outcome.ok, reason: outcome.reason)
        } catch {
            // Un échec réseau ne consomme pas le code : il sera retenté à la prochaine connexion.
            return (friendlyMessage(error), true)
        }
    }

    /// Switches the active identity. The server is the only judge: `acting_uid()`
    /// re-checks OWNER, is_editorial and managed_by. 2FA is optional and never a
    /// condition (migration 45).
    func switchIdentity(to id: UUID) async throws {
        guard let accountId else { throw NovaError("Session expirée. Reconnectez-vous.") }
        Supa.act(as: id == accountId ? nil : id)
        userId = id
        profile = nil
        await loadProfile()
    }

    // MARK: - Social providers

    /// Reads the project's public auth settings to know which providers are switched on.
    func providerEnabled(_ name: String) async -> Bool? {
        guard let url = URL(string: Config.EXPO_PUBLIC_SUPABASE_URL + "/auth/v1/settings") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Config.EXPO_PUBLIC_SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let external = obj?["external"] as? [String: Any]
            return external?[name] as? Bool
        } catch {
            return nil
        }
    }

    func signInWithOAuth(_ provider: Provider, name: String) async throws {
        if await providerEnabled(name) == false {
            throw NovaError("La connexion avec \(name.capitalized) n'est pas encore activée pour NovaMeet. Utilisez votre e-mail en attendant.")
        }
        _ = try await Supa.auth.signInWithOAuth(provider: provider, redirectTo: Supa.redirectURL)
    }

    // Sign in with Apple — native sheet, token exchanged with Supabase.
    private(set) var currentNonce: String?

    func prepareAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        currentNonce = nonce
        request.requestedScopes = [.fullName, .email]
        request.nonce = Self.sha256(nonce)
    }

    func completeApple(_ result: Result<ASAuthorization, Error>) async throws {
        switch result {
        case .failure(let error):
            if let authError = error as? ASAuthorizationError, authError.code == .canceled { return }
            throw error
        case .success(let auth):
            guard let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8),
                  let nonce = currentNonce else {
                throw NovaError("Apple n'a pas renvoyé d'identifiant valide.")
            }
            if await providerEnabled("apple") == false {
                throw NovaError("La connexion avec Apple n'est pas encore activée côté serveur NovaMeet.")
            }
            _ = try await Supa.auth.signInWithIdToken(
                credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce)
            )
            if let given = credential.fullName?.givenName {
                let family = credential.fullName?.familyName ?? ""
                _ = try? await Supa.auth.update(user: UserAttributes(data: [
                    "first_name": .string(given), "last_name": .string(family),
                ]))
            }
        }
    }

    // MARK: - Sign out / delete

    func signOut(everywhere: Bool = false) async throws {
        await CallManager.shared.stop()
        await PushCenter.shared.signOut()
        if everywhere {
            if let id = accountId { RememberedAccounts.remove(id) }
            try await Supa.auth.signOut(scope: .global)
            return
        }
        // Normal sign-out: remember the account (tokens behind Face ID) and forget the session locally
        // without revoking it, so the profile bubble can reconnect quickly.
        if let s = try? await Supa.auth.session, s.user.id == accountId, await rememberCurrentAccount(s) {
            NovaAuthStorage.wipeLocal()
            clearLocal()
        } else {
            try await Supa.auth.signOut(scope: .local)
        }
    }

    private func rememberCurrentAccount(_ s: Session) async -> Bool {
        guard let rows: [Profile] = try? await Supa.base.from("profiles").select().eq("id", value: s.user.id.uuidString).limit(1).execute().value,
              let p = rows.first else { return false }
        let a = RememberedAccount(id: s.user.id, name: p.name, username: p.username, avatarURL: p.avatarUrl,
                                  email: s.user.email, hasTokens: true, lastUsed: Date())
        return RememberedAccounts.save(a, tokens: RememberedTokens(access: s.accessToken, refresh: s.refreshToken))
    }

    /// Face ID reconnection from a remembered profile bubble.
    func quickSignIn(_ account: RememberedAccount) async throws {
        let t = try await RememberedAccounts.tokens(for: account.id)
        do {
            _ = try await Supa.auth.setSession(accessToken: t.access, refreshToken: t.refresh)
            // Tokens rotated: the stored copy is stale, a fresh one is saved at the next sign-out.
            RememberedAccounts.dropTokens(account.id)
        } catch {
            RememberedAccounts.dropTokens(account.id)
            throw NovaError("Cette session a expiré ou a été révoquée. Entrez votre mot de passe.")
        }
    }

    func deleteAccount() async throws {
        let response: DeleteAccountResponse = try await Supa.client.functions.invoke(
            "delete-account",
            options: FunctionInvokeOptions(method: .post)
        )
        guard response.deleted else { throw NovaError("La suppression n'a pas été confirmée par le serveur.") }
        await CallManager.shared.stop()
        // The server deleted the user: clear the local session only now.
        try? await Supa.auth.signOut(scope: .local)
        clearLocal()
    }

    // MARK: - Helpers

    private static func randomNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<length { result.append(charset[Int(generator.next() % UInt64(charset.count))]) }
        return result
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

struct NovaError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
