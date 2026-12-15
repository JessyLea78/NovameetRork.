import Foundation
import Security
import LocalAuthentication
import Supabase

/// Accounts remembered on this device for quick reconnection (Instagram / Snapchat style).
/// No password is ever stored: only the Supabase session tokens, in the Keychain behind an access control
/// that requires Face ID / Touch ID / the device passcode. A revoked session simply fails to restore.
nonisolated struct RememberedAccount: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var username: String
    var avatarURL: String?
    var email: String?
    var hasTokens: Bool
    var lastUsed: Date
}

nonisolated struct RememberedTokens: Codable, Sendable { let access: String; let refresh: String }

nonisolated enum RememberedAccounts {
    private static let metaService = "app.novameet.remembered.meta"
    private static let tokenService = "app.novameet.remembered.tokens"
    static let limit = 5

    // MARK: Metadata (readable without prompt, no secret)

    static func list() -> [RememberedAccount] {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: metaService,
                                kSecAttrAccount as String: "list", kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
              let items = try? JSONDecoder().decode([RememberedAccount].self, from: d) else { return [] }
        return items.sorted { $0.lastUsed > $1.lastUsed }
    }

    private static func writeList(_ items: [RememberedAccount]) {
        guard let d = try? JSONEncoder().encode(items) else { return }
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: metaService, kSecAttrAccount as String: "list"]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = d
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    // MARK: Tokens (protected by biometrics / passcode)

    @discardableResult
    static func save(_ account: RememberedAccount, tokens: RememberedTokens) -> Bool {
        guard let ac = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .userPresence, nil),
              let data = try? JSONEncoder().encode(tokens) else { return false }
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: tokenService,
                                   kSecAttrAccount as String: account.id.uuidString]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessControl as String] = ac
        guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { return false }
        var items = list().filter { $0.id != account.id }
        var a = account
        a.hasTokens = true
        items.append(a)
        // Keep the most recent accounts only.
        items = Array(items.sorted { $0.lastUsed > $1.lastUsed }.prefix(limit))
        writeList(items)
        return true
    }

    /// Triggers the Face ID / passcode prompt.
    static func tokens(for id: UUID) async throws -> RememberedTokens {
        try await Task.detached {
            let ctx = LAContext()
            ctx.localizedReason = "Se reconnecter à votre compte NovaMeet"
            let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: tokenService,
                                    kSecAttrAccount as String: id.uuidString, kSecReturnData as String: true,
                                    kSecUseAuthenticationContext as String: ctx]
            var out: AnyObject?
            let status = SecItemCopyMatching(q as CFDictionary, &out)
            if status == errSecUserCanceled || status == errSecAuthFailed { throw NovaError("Authentification annulée.") }
            guard status == errSecSuccess, let d = out as? Data, let t = try? JSONDecoder().decode(RememberedTokens.self, from: d) else {
                throw NovaError("Cette session n'est plus disponible. Entrez votre mot de passe.")
            }
            return t
        }.value
    }

    static func dropTokens(_ id: UUID) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: tokenService,
                       kSecAttrAccount as String: id.uuidString] as CFDictionary)
        var items = list()
        if let i = items.firstIndex(where: { $0.id == id }) { items[i].hasTokens = false; writeList(items) }
    }

    /// Removes the account from this device and revokes its server session (Face ID required to read the tokens).
    /// If the tokens are unreadable (cancelled, already gone) the local copy is still removed; the server session
    /// then expires on its own or can be revoked with « Tout déconnecter ».
    @discardableResult
    static func revokeAndRemove(_ account: RememberedAccount) async -> Bool {
        var revoked = false
        if account.hasTokens, let t = try? await tokens(for: account.id) {
            let temp = SupabaseClient(
                supabaseURL: URL(string: Config.EXPO_PUBLIC_SUPABASE_URL)!,
                supabaseKey: Config.EXPO_PUBLIC_SUPABASE_ANON_KEY,
                options: .init(auth: .init(storage: MemoryAuthStorage(), autoRefreshToken: false, emitLocalSessionAsInitialSession: false)))
            if (try? await temp.auth.setSession(accessToken: t.access, refreshToken: t.refresh)) != nil {
                // `.local` revokes this session only (not the user's other devices) on the server.
                revoked = (try? await temp.auth.signOut(scope: .local)) != nil
            }
        }
        remove(account.id)
        return revoked
    }

    /// Removes the account from this device entirely.
    static func remove(_ id: UUID) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: tokenService,
                       kSecAttrAccount as String: id.uuidString] as CFDictionary)
        writeList(list().filter { $0.id != id })
    }
}

/// Auth storage that wraps Supabase's default Keychain storage and can forget the local session without
/// calling the server (so a remembered session stays valid for quick reconnection).
nonisolated struct NovaAuthStorage: AuthLocalStorage {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var keys = Set<String>()
    private let inner = AuthClient.Configuration.defaultLocalStorage

    private func track(_ key: String) { Self.lock.lock(); Self.keys.insert(key); Self.lock.unlock() }

    func store(key: String, value: Data) throws { track(key); try inner.store(key: key, value: value) }
    func retrieve(key: String) throws -> Data? { track(key); return try inner.retrieve(key: key) }
    func remove(key: String) throws { track(key); try inner.remove(key: key) }

    static func wipeLocal() {
        lock.lock(); let all = keys; lock.unlock()
        let inner = AuthClient.Configuration.defaultLocalStorage
        for k in all { try? inner.remove(key: k) }
    }
}

