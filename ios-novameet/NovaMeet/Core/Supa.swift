import Foundation
import Supabase

/// Supabase access. Only the public (anon / sb_publishable_) key is ever used here.
/// `base` owns the real account (auth, realtime, calls). `client` is the active identity: the account itself, or an
/// official NovaMeet profile the OWNER manages, sent as `x-nova-acting-as` and re-checked by the server
/// (OWNER only, TOTP session, managed profile only).
enum Supa {
    static let isConfigured: Bool = {
        let url = Config.EXPO_PUBLIC_SUPABASE_URL
        let key = Config.EXPO_PUBLIC_SUPABASE_ANON_KEY
        guard !url.isEmpty, !key.isEmpty, URL(string: url)?.host != nil else { return false }
        // Refuse secret keys outright: they must never ship in the app.
        if key.hasPrefix("sb_secret_") { return false }
        return key.hasPrefix("sb_publishable_") || key.hasPrefix("eyJ")
    }()

    private static var url: URL { URL(string: Config.EXPO_PUBLIC_SUPABASE_URL) ?? URL(string: "https://not-configured.supabase.co")! }
    private static var key: String { isConfigured ? Config.EXPO_PUBLIC_SUPABASE_ANON_KEY : "not-configured" }

    static let base: SupabaseClient = SupabaseClient(
        supabaseURL: url,
        supabaseKey: key,
        options: .init(auth: .init(storage: NovaAuthStorage(), emitLocalSessionAsInitialSession: true))
    )

    /// Authentication always belongs to the real account.
    static var auth: AuthClient { base.auth }

    nonisolated(unsafe) private static var actingClient: SupabaseClient?
    /// The managed profile currently in use, or nil for the account itself.
    nonisolated(unsafe) private(set) static var actingId: UUID?

    /// Data client of the active identity.
    static var client: SupabaseClient { actingClient ?? base }

    /// Identity that content is read and written as.
    static var currentId: UUID? { actingId ?? base.auth.currentUser?.id }

    /// Switches the data client to a managed profile (nil = back to the account).
    static func act(as id: UUID?) {
        guard let id, id != base.auth.currentUser?.id else {
            actingClient = nil
            actingId = nil
            return
        }
        let auth = base.auth
        actingClient = SupabaseClient(
            supabaseURL: url,
            supabaseKey: key,
            options: .init(
                auth: .init(storage: MemoryAuthStorage(), storageKey: "nova-acting", accessToken: { try await auth.session.accessToken }),
                global: .init(headers: ["x-nova-acting-as": id.uuidString.lowercased()])
            )
        )
        actingId = id
    }

    /// Public bucket: avatars and banners only.
    static let mediaBucket = "media"
    /// Private bucket: post, story and message media, read through signed URLs.
    static let privateBucket = "private-media"
    /// App scheme used by OAuth and as fallback of the web callback page.
    static let redirectURL = URL(string: "novameet://login-callback")!
    /// Free NovaMeet website (Rork hosting) that receives e-mail links and hands them back to the app.
    static let webHost = "novameet-j8czgwt.rork.app"
    static func emailRedirect(_ flow: String) -> URL {
        URL(string: "https://\(webHost)/auth/callback?flow=\(flow)")!
    }

    /// True for links that carry an authentication result (e-mail confirmation, reset, OAuth).
    static func isAuthCallback(_ url: URL) -> Bool {
        if url.scheme == "novameet" { return url.host == "login-callback" }
        return url.host?.lowercased() == webHost && url.path.hasPrefix("/auth/callback")
    }
}

/// Throw-away session storage for the acting client (it never stores a session: tokens come from `base`).
nonisolated final class MemoryAuthStorage: AuthLocalStorage, @unchecked Sendable {
    private var items: [String: Data] = [:]
    private let lock = NSLock()
    func store(key: String, value: Data) throws { lock.withLock { items[key] = value } }
    func retrieve(key: String) throws -> Data? { lock.withLock { items[key] } }
    func remove(key: String) throws { lock.withLock { _ = items.removeValue(forKey: key) } }
}

/// Human-readable French error messages for anything Supabase or the network throws.
func friendlyMessage(_ error: Error) -> String {
    if let urlError = error as? URLError {
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return "Pas de connexion Internet. Vérifiez votre réseau et réessayez."
        case .timedOut:
            return "Le serveur met trop de temps à répondre. Réessayez dans un instant."
        case .cancelled:
            return "Opération annulée."
        default:
            return "Erreur réseau (\(urlError.code.rawValue)). Réessayez."
        }
    }
    let raw = String(describing: error)
    let text = (error as? LocalizedError)?.errorDescription ?? raw
    let lower = (text + " " + raw).lowercased()
    // Never expose provider quota/payment diagnostics to a member. These failures
    // are for operator monitoring; the app gives a neutral, non-technical response.
    if lower.contains("exceed_cached_egress_quota") || lower.contains("exceed_egress_quota")
        || lower.contains("quota exceeded") || lower.contains("payment required")
        || lower.contains("http 402") || lower.contains("status code 402") {
        return "NovaMeet ne peut pas terminer cette action pour le moment. Réessayez plus tard."
    }
    if lower.contains("invalid login credentials") || lower.contains("invalid_credentials") {
        return "Adresse e-mail ou mot de passe incorrect."
    }
    if lower.contains("email not confirmed") || lower.contains("email_not_confirmed") {
        return "Votre adresse e-mail n'est pas encore confirmée. Ouvrez le lien reçu par e-mail."
    }
    if lower.contains("user already registered") || lower.contains("user_already_exists") {
        return "Un compte existe déjà avec cette adresse e-mail."
    }
    if lower.contains("rate limit") || lower.contains("over_email_send_rate_limit") || lower.contains("too many") {
        return "Trop de tentatives. Patientez quelques minutes avant de réessayer."
    }
    if lower.contains("password should be") || lower.contains("weak_password") {
        return "Mot de passe trop faible. Utilisez au moins 8 caractères avec lettres et chiffres."
    }
    if lower.contains("provider is not enabled") || lower.contains("unsupported provider") {
        return "Ce mode de connexion n'est pas encore activé pour NovaMeet."
    }
    if lower.contains("token has expired") || lower.contains("otp_expired") || lower.contains("invalid token") {
        return "Ce lien ou ce code a expiré ou n'est pas valide. Demandez-en un nouveau."
    }
    if lower.contains("acting_forbidden") {
        return "Ce profil officiel nécessite la vérification en deux étapes (2FA) du compte propriétaire."
    }
    if lower.contains("mfa_verification_failed") || lower.contains("invalid totp") || lower.contains("mfa_challenge_expired") {
        return "Code de vérification incorrect ou expiré. Saisissez le code à 6 chiffres affiché maintenant."
    }
    if lower.contains("flow_state_not_found") || lower.contains("code verifier") || lower.contains("code_verifier") || lower.contains("pkce") {
        return "Ce lien doit être ouvert sur l'appareil où la demande a été faite. Sinon, utilisez le code reçu par e-mail."
    }
    if lower.contains("mfa_factor_name_conflict") || lower.contains("friendly name") {
        return "Une configuration 2FA est déjà en cours. Réessayez."
    }
    if lower.contains("create_founder_invitation_for_user") && (lower.contains("pgrst202") || lower.contains("could not find the function")) {
        return "Les invitations par profil ne sont pas configurées côté serveur. Aucune invitation n’a été créée. Contactez l’administrateur."
    }
    if lower.contains("founder_notification_missing") {
        return "L’invitation n’a pas été confirmée dans l’inbox du destinataire. Aucune réussite n’est annoncée."
    }
    if lower.contains("invitation_deja_active") {
        return "Une invitation fondateur est déjà en attente pour ce profil."
    }
    if lower.contains("profiles_username_key") {
        return "Ce nom d'utilisateur est déjà pris."
    }
    if lower.contains("already_founder") {
        return "Ce membre possède déjà un rôle fondateur."
    }
    if lower.contains("founders_full") {
        return "Tous les numéros fondateurs disponibles sont déjà attribués."
    }
    if lower.contains("profile_not_found") || lower.contains("user_not_found") {
        return "Ce profil de membre n'est plus disponible. Actualisez la liste et réessayez."
    }
    if lower.contains("duplicate key") || lower.contains("23505") {
        return "Conflit d'unicité côté serveur. L'opération n'a pas été effectuée."
    }
    if lower.contains("row-level security") || lower.contains("42501") {
        return "Action non autorisée."
    }
    if lower.contains("database error saving new user") {
        return "Le serveur n'a pas pu créer le compte. Réessayez avec un autre nom d'utilisateur."
    }
    if lower.contains("cancel") {
        return "Connexion annulée."
    }
    return text
}
