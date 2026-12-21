import Foundation
import Supabase

// MARK: - Server payloads (nonisolated: decoded from the backend)

nonisolated struct FounderClaimResult: Decodable, Sendable {
    let role: String?
    let founder_number: Int?
}

nonisolated struct ReferralHistoryItem: Decodable, Sendable, Identifiable {
    let referred_id: UUID?
    let username: String?
    let display_name: String?
    let avatar_url: String?
    let created_at: String?
    let status: String?
    let status_reason: String?
    var id: UUID { referred_id ?? UUID() }
}

nonisolated struct ReferralStatsData: Decodable, Sendable {
    var total: Int = 0
    var pending: Int = 0
    var validated: Int = 0
    var rejected: Int = 0
    var history: [ReferralHistoryItem] = []
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        total = (try? c.decode(Int.self, forKey: .total)) ?? 0
        pending = (try? c.decode(Int.self, forKey: .pending)) ?? 0
        validated = (try? c.decode(Int.self, forKey: .validated)) ?? 0
        rejected = (try? c.decode(Int.self, forKey: .rejected)) ?? 0
        history = (try? c.decode([ReferralHistoryItem].self, forKey: .history)) ?? []
    }
    enum CodingKeys: String, CodingKey { case total, pending, validated, rejected, history }
}

nonisolated struct ReferralOutcome: Decodable, Sendable {
    let ok: Bool
    let reason: String?
}

nonisolated struct CoinLedgerRow: Decodable, Sendable, Identifiable {
    let id: Int64
    let delta: Int
    let reason: String
    let created_at: String?
}

enum FoundersAPI {
    static func claimFounder(token: String) async throws -> FounderClaimResult {
        struct P: Encodable, Sendable { let p_token: String }
        return try await Supa.base.rpc("claim_founder", params: P(p_token: token)).execute().value
    }

    nonisolated struct Overview: Decodable, Sendable { let members: Int; let remaining: Int; let capacity: Int }
    static func overview() async -> Overview? {
        try? await Supa.base.rpc("founder_overview").execute().value
    }

    static func foundersCount() async -> Int {
        (try? await Supa.base.rpc("founders_count").execute().value) ?? 0
    }

    static func referralStats() async throws -> ReferralStatsData {
        try await Supa.base.rpc("referral_stats").execute().value
    }

    static func registerReferral(username: String) async throws -> ReferralOutcome {
        struct P: Encodable, Sendable { let p_username: String }
        return try await Supa.base.rpc("register_referral_by_username", params: P(p_username: username)).execute().value
    }

    // MARK: - Tableau de parrainage (option A : aucun traçage de clics)

    nonisolated struct ReferralBoard: Decodable, Sendable {
        let code: String
        let attributed: Int
        let confirmed: Int
        let pending: Int
        let validated: Int
        let rejected: Int
        let last_at: Date?
    }

    /// Ses cinq compteurs réels : comptes attribués, inscriptions confirmées (e-mail
    /// vérifié), en attente, validés, refusés. Le serveur n'accepte que le fondateur
    /// lui-même (ou le OWNER) : `founder_required` sinon.
    static func referralBoard() async throws -> ReferralBoard {
        try await Supa.base.rpc("founder_referral_board").execute().value
    }

    nonisolated struct OwnerReferralRow: Decodable, Sendable, Identifiable {
        let founder_number: Int
        let user_id: UUID
        let username: String?
        let display_name: String?
        let attributed: Int
        let confirmed: Int
        let pending: Int
        let validated: Int
        let rejected: Int
        var id: UUID { user_id }
    }

    /// Vue globale OWNER (chaque fondateur et ses résultats). `assert_owner()` côté serveur.
    static func ownerReferralOverview() async throws -> [OwnerReferralRow] {
        try await Supa.base.rpc("owner_referral_overview").execute().value
    }

    static func coinBalance() async -> Int64 {
        (try? await Supa.base.rpc("nova_coin_balance").execute().value) ?? 0
    }

    static func coinLedger(accountId: UUID) async -> [CoinLedgerRow] {
        (try? await Supa.base.from("nova_coin_ledger")
            .select("id,delta,reason,created_at")
            .eq("user_id", value: accountId.uuidString)
            .order("created_at", ascending: false)
            .limit(50)
            .execute().value) ?? []
    }

    /// French explanation for every `register_referral_by_username` reason.
    static func referralMessage(ok: Bool, reason: String?) -> (text: String, isError: Bool) {
        if ok { return ("Parrainage enregistré. Il sera validé après vérification.", false) }
        switch reason {
        case "own_code":
            return ("C’est votre propre code : vous ne pouvez pas vous parrainer vous-même.", true)
        case "already_registered":
            return ("Ce parrainage est déjà enregistré pour votre compte.", true)
        case "not_found":
            return ("Aucun compte NovaMeet ne correspond à ce code.", true)
        case "account_too_old":
            return ("Votre compte est trop ancien pour enregistrer un parrainage. Seuls les comptes créés il y a moins de 2 jours peuvent être parrainés.", true)
        case "not_signed_in":
            return ("Connectez-vous à NovaMeet pour enregistrer ce parrainage.", true)
        default:
            return ("Impossible d’enregistrer ce parrainage pour le moment. Réessayez plus tard.", true)
        }
    }

    static func claimErrorMessage(_ error: Error) -> String {
        let raw = (error as? LocalizedError)?.errorDescription ?? "\(error)"
        if raw.contains("invalid_invitation") { return "Cette invitation fondateur est invalide ou a expiré." }
        if raw.contains("already_member") { return "Votre compte fait déjà partie des membres fondateurs." }
        if raw.contains("founders_full") { return "Les 100 places de membres fondateurs sont toutes attribuées." }
        if raw.contains("forbidden") { return "Connectez-vous pour utiliser cette invitation." }
        return friendlyMessage(error)
    }
}
