import Foundation
import Observation
import Supabase

/// Role of an account as decided by the server (`app_roles`, `badge_of`). Never computed on the device.
nonisolated struct RoleBadge: Decodable, Hashable, Sendable {
    let role: String?
    let founder_number: Int?
    let star: Bool?

    var isOwner: Bool { role == "owner" }
    var isFounder: Bool { role == "founder" || role == "owner" }
    /// "001", "042"…
    var numberText: String? { founder_number.map { String(format: "%03d", $0) } }
}

nonisolated struct FeatureFlag: Decodable, Hashable, Sendable {
    let key: String
    let enabled: Bool
    let note: String?
}

/// Role and feature switches of the signed-in account (the real account, not the active identity).
@Observable
final class RoleCenter {
    static let shared = RoleCenter()

    private(set) var badge = RoleBadge(role: nil, founder_number: nil, star: nil)
    private(set) var flags: [String: Bool] = [:]
    private(set) var loadedFor: UUID?

    var isOwner: Bool { badge.isOwner }
    var isFounder: Bool { badge.isFounder }
    /// OWNER can enter the founder space, but receives a personal referral only if
    /// the server actually assigned the separate `founder` role.
    var hasFounderReferral: Bool { badge.role == "founder" }
    func flag(_ key: String) -> Bool { flags[key] ?? false }

    func refresh(accountId: UUID?) async {
        guard let accountId else {
            badge = RoleBadge(role: nil, founder_number: nil, star: nil)
            flags = [:]
            loadedFor = nil
            return
        }
        if let b: RoleBadge = try? await Supa.base.rpc("badge_of", params: ["p_user": accountId.uuidString.lowercased()]).execute().value {
            badge = b
        }
        if let rows: [FeatureFlag] = try? await Supa.base.from("feature_flags").select("key,enabled,note").execute().value {
            flags = Dictionary(uniqueKeysWithValues: rows.map { ($0.key, $0.enabled) })
        }
        loadedFor = accountId
    }

    /// Public badge of any profile (owner star, founder number). Cached for the session.
    /// Role badges by user. `.some(nil)` caches "no role" so lists (feed, search,
    /// comments) never ask the server twice for the same plain account.
    private var cache: [UUID: RoleBadge?] = [:]
    private var inflight: [UUID: Task<RoleBadge?, Never>] = [:]

    func badge(of user: UUID) async -> RoleBadge? {
        if let c = cache[user] { return c }
        if let t = inflight[user] { return await t.value }
        let t = Task<RoleBadge?, Never> {
            try? await Supa.base.rpc("badge_of", params: ["p_user": user.uuidString.lowercased()]).execute().value
        }
        inflight[user] = t
        let b = await t.value
        inflight[user] = nil
        cache[user] = .some(b)
        return b
    }
}
