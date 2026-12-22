import Foundation
import Supabase

// MARK: - Models (server RPCs from migration 23, OWNER only since migration 45)

nonisolated struct OwnerOverview: Decodable, Sendable {
    var total_users: Int = 0
    var new_24h: Int = 0
    var new_7d: Int = 0
    var posts: Int = 0
    var founders: Int = 0
    var places_left: Int = 0
    var reports: Int = 0
    var suspended: Int = 0
    var pending_certifications: Int = 0
    var scheduled_posts: Int = 0
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v(_ k: CodingKeys) -> Int { (try? c.decode(Int.self, forKey: k)) ?? 0 }
        total_users = v(.total_users); new_24h = v(.new_24h); new_7d = v(.new_7d)
        posts = v(.posts); founders = v(.founders); places_left = v(.places_left)
        reports = v(.reports); suspended = v(.suspended)
        pending_certifications = v(.pending_certifications); scheduled_posts = v(.scheduled_posts)
    }
    enum CodingKeys: String, CodingKey {
        case total_users, new_24h, new_7d, posts, founders, places_left, reports, suspended, pending_certifications, scheduled_posts
    }
}

nonisolated struct AdminUser: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let username: String
    let display_name: String?
    let avatar_url: String?
    let created_at: Date?
    let is_verified: Bool?
    let is_editorial: Bool?
    let app_role: String?
    let founder_number: Int?
    let posts_count: Int?
    let reports_count: Int?
    let suspended: Bool?
    var avatarURL: URL? { avatar_url.flatMap(URL.init(string:)) }
    var roleText: String {
        if app_role == "owner" { return "OWNER" }
        if let n = founder_number { return String(format: "Fondateur n°%03d", n) }
        if is_editorial == true { return "Profil officiel" }
        return "Membre"
    }
}

nonisolated struct AdminUserDetail: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let username: String
    let display_name: String?
    let avatar_url: String?
    let created_at: Date?
    let is_verified: Bool?
    let is_editorial: Bool?
    let app_role: String?
    let founder_number: Int?
    let posts_count: Int?
    let reports_count: Int?
    let suspended: Bool?
    let suspension_reason: String?
    var avatarURL: URL? { avatar_url.flatMap(URL.init(string:)) }
    var roleText: String {
        if app_role == "owner" { return "OWNER" }
        if let n = founder_number { return String(format: "Fondateur n°%03d", n) }
        if is_editorial == true { return "Profil officiel" }
        return "Membre"
    }
}

nonisolated struct AdminFounder: Decodable, Identifiable, Hashable, Sendable {
    var id: UUID { user_id }
    let user_id: UUID
    let role: String
    let founder_number: Int?
    let granted_at: Date?
    let username: String?
    let display_name: String?
    let avatar_url: String?
    var avatarURL: URL? { avatar_url.flatMap(URL.init(string:)) }
}

nonisolated struct FounderInvitationRow: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let note: String?
    let created_at: Date?
    let expires_at: Date?
    let used_by: UUID?
    let used_at: Date?
    let revoked_at: Date?
    let invited_user_id: UUID?
    let invited_username: String?
    let refused_at: Date?
    let short_code: String?
    let statut: String?
    var statusText: String {
        switch statut {
        case "acceptee": return "Acceptée"
        case "refusee": return "Refusée"
        case "annulee": return "Annulée"
        case "expiree": return "Expirée"
        case "en_attente": return "En attente"
        default: break
        }
        if used_at != nil { return "Utilisée" }
        if refused_at != nil { return "Refusée" }
        if revoked_at != nil { return "Révoquée" }
        if let e = expires_at, e < Date() { return "Expirée" }
        return "Active"
    }
    var isActive: Bool { used_at == nil && refused_at == nil && revoked_at == nil && (expires_at ?? .distantFuture) >= Date() }
}

nonisolated struct AdminCertRequest: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let user_id: UUID
    let username: String?
    let display_name: String?
    let status: String
    let adult_confirmed: Bool?
    let has_document: Bool?
    let created_at: Date?
    let reviewed_by: UUID?
    let reviewed_at: Date?
}

nonisolated struct AdminReport: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let created_at: Date?
    let reason: String?
    let reporter_id: UUID?
    let reporter_username: String?
    let reporter_display_name: String?
    let target_user_id: UUID?
    let target_username: String?
    let target_post_id: UUID?
    let target_comment_id: UUID?
}

nonisolated struct OwnerSessionRow: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let created_at: Date?
    let updated_at: Date?
    let user_agent: String?
    let ip: String?
    let aal: String?
}

nonisolated struct OwnerAuditRow: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let created_at: Date?
    let ip_address: String?
    let action: String?
}

nonisolated struct ScheduledPostRow: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let user_id: UUID
    let username: String?
    let display_name: String?
    let kind: String?
    let caption: String?
    let publish_at: Date?
    let created_at: Date?
}

// MARK: - API

enum AdminAPI {
    /// True when the server refused the call for missing 2FA / not OWNER (mfa_required, forbidden, 42501).
    static func isMFAError(_ error: Error) -> Bool {
        let s = (String(describing: error) + " " + ((error as? LocalizedError)?.errorDescription ?? "")).lowercased()
        return s.contains("mfa_required") || s.contains("forbidden") || s.contains("42501")
            || s.contains("aal2") || s.contains("mfa") || s.contains("row-level security")
    }

    static func overview() async throws -> OwnerOverview {
        try await Supa.base.rpc("owner_overview").execute().value
    }
    static func searchUsers(query: String, offset: Int) async throws -> [AdminUser] {
        struct P: Encodable, Sendable { let p_query: String; let p_offset: Int }
        return try await Supa.base.rpc("owner_search_users", params: P(p_query: query, p_offset: offset)).execute().value
    }
    static func userDetail(_ id: UUID) async throws -> AdminUserDetail? {
        let rows: [AdminUserDetail] = try await Supa.base.rpc("owner_user_detail", params: ["p_user": id.uuidString]).execute().value
        return rows.first
    }
    static func suspend(_ id: UUID, reason: String?) async throws {
        struct P: Encodable, Sendable { let p_user: String; let p_reason: String? }
        _ = try await Supa.base.rpc("admin_suspend_user", params: P(p_user: id.uuidString, p_reason: reason)).execute()
    }
    static func unsuspend(_ id: UUID) async throws {
        _ = try await Supa.base.rpc("admin_unsuspend_user", params: ["p_user": id.uuidString]).execute()
    }
    static func founders() async throws -> [AdminFounder] {
        try await Supa.base.rpc("owner_founders").execute().value
    }
    /// Assigns the next free server-selected founder number to this existing account.
    /// The scalar return is the number actually committed by the atomic server RPC.
    static func assignPersonalFounder(_ id: UUID) async throws -> Int {
        do {
            return try await Supa.base.rpc("assign_personal_founder", params: ["p_user": id.uuidString.lowercased()]).execute().value
        } catch {
            // Older deployed signatures returned void. The call may have committed even
            // if decoding that legacy response failed; reconcile against the authoritative
            // founder list before showing an error or inviting a duplicate retry.
            if let current = try? await founders(),
               let existing = current.first(where: { $0.user_id == id }),
               let number = existing.founder_number {
                return number
            }
            throw error
        }
    }
    static func invitations() async throws -> [FounderInvitationRow] {
        try await Supa.base.rpc("owner_founder_invitations_v2").execute().value
    }
    static func createInvitation(note: String?) async throws -> String {
        struct P: Encodable, Sendable { let p_note: String? }
        return try await Supa.base.rpc("create_founder_invitation", params: P(p_note: note)).execute().value
    }
    static func createInvitationShare(note: String?) async throws -> FounderShareResult {
        try await FoundersAPI.createFounderInvitationShare(note: note)
    }
    static func revokeInvitation(_ id: UUID) async throws {
        _ = try await Supa.base.rpc("revoke_founder_invitation", params: ["p_id": id.uuidString]).execute()
    }

    nonisolated struct FounderInvitationDelivery: Decodable, Sendable {
        let invitation_id: UUID
        let notification_id: UUID
        let in_app_notification_created: Bool
    }

    /// Invite le compte exact sélectionné par l'OWNER. Cette voie ne retombe jamais
    /// sur une invitation partageable ou un DM : si la RPC/lifecycle serveur manque,
    /// l'opération échoue sans créer un doublon. Le wrapper vérifie la ligne d'inbox.
    @discardableResult
    static func createInvitationForProfile(userId: UUID, note: String?) async throws -> String {
        struct P: Encodable, Sendable { let p_user_id: String; let p_note: String? }
        let result: FounderInvitationDelivery = try await Supa.base
            .rpc("create_founder_invitation_for_user_v2", params: P(p_user_id: userId.uuidString.lowercased(), p_note: note))
            .execute().value
        guard result.in_app_notification_created else {
            throw NovaError("founder_notification_missing : aucune notification n’a été ajoutée à l’inbox.")
        }

        // APNs is separate and best-effort. The text below confirms persisted in-app
        // inbox state only and explicitly does not claim that a push reached a device.
        struct PushRequest: Encodable, Sendable { let founder_invitation_id: String }
        _ = try? await Supa.base.functions.invoke(
            "push",
            options: FunctionInvokeOptions(method: .post,
                body: PushRequest(founder_invitation_id: result.invitation_id.uuidString.lowercased()))
        )
        return "Invitation liée à ce compte; notification enregistrée dans son inbox. Push non confirmé."
    }
    static func certifications() async throws -> [AdminCertRequest] {
        try await Supa.base.rpc("owner_certification_requests").execute().value
    }
    static func reviewCertification(_ id: UUID, action: String) async throws {
        struct P: Encodable, Sendable { let p_id: String; let p_action: String }
        _ = try await Supa.base.rpc("admin_review_certification", params: P(p_id: id.uuidString, p_action: action)).execute()
    }
    static func recentReports(limit: Int = 50) async throws -> [AdminReport] {
        struct P: Encodable, Sendable { let p_limit: Int }
        return try await Supa.base.rpc("owner_recent_reports", params: P(p_limit: limit)).execute().value
    }
    static func flags() async throws -> [FeatureFlag] {
        try await Supa.base.from("feature_flags").select("key,enabled,note").order("key").execute().value
    }
    static func setFlag(_ key: String, enabled: Bool) async throws {
        struct P: Encodable, Sendable { let p_key: String; let p_enabled: Bool }
        _ = try await Supa.base.rpc("set_feature_flag", params: P(p_key: key, p_enabled: enabled)).execute()
    }
    static func sessions() async throws -> [OwnerSessionRow] {
        try await Supa.base.rpc("owner_sessions").execute().value
    }
    static func revokeSession(_ id: UUID) async throws {
        _ = try await Supa.base.rpc("owner_revoke_session", params: ["p_id": id.uuidString]).execute()
    }
    static func auditLog() async throws -> [OwnerAuditRow] {
        try await Supa.base.rpc("owner_audit_log").execute().value
    }
    static func scheduledPosts(profile: UUID?) async throws -> [ScheduledPostRow] {
        struct P: Encodable, Sendable { let p_profile: String? }
        return try await Supa.base.rpc("owner_scheduled_posts", params: P(p_profile: profile?.uuidString)).execute().value
    }
    static func reschedule(post: UUID, at date: Date) async throws {
        struct P: Encodable, Sendable { let p_post: String; let p_publish_at: String }
        let iso = ISO8601DateFormatter().string(from: date)
        _ = try await Supa.base.rpc("admin_reschedule_post", params: P(p_post: post.uuidString, p_publish_at: iso)).execute()
    }
}

/// French date helpers for the admin center.
enum AdminDates {
    static func day(_ d: Date?) -> String {
        guard let d else { return "—" }
        return d.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated).year())
    }
    static func dateTime(_ d: Date?) -> String {
        guard let d else { return "—" }
        return d.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated).year().hour().minute())
    }
}
