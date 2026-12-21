import Foundation
import LocalAuthentication
import Security
import SwiftUI

/// Accès à l'Espace fondateur et au Centre OWNER.
///
/// Deux principes, conformes à la demande :
///  1. **Aucune obligation de 2FA.** L'accès ne dépend jamais d'un facteur TOTP : c'est le
///     serveur qui décide (rôle OWNER + politiques RLS). L'application n'ajoute aucune
///     condition liée à la double authentification.
///  2. **Face ID facultatif mais réellement lié au compte.** Si l'OWNER active la protection,
///     un secret aléatoire est scellé dans le trousseau avec l'empreinte biométrique/le code
///     de l'appareil (`biometryCurrentSet`/`userPresence`) ; sans ce déverrouillage, l'écran
///     reste fermé. Ce secret ne remplace jamais l'authentification serveur : la session
///     Supabase (JWT) et les vérifications RLS restent seules autorisantes côté serveur.
/// Liaison Face ID / code iPhone ↔ compte OWNER, matérialisée par un secret scellé au trousseau.
nonisolated enum OwnerBiometrics {
    private static let service = "app.novameet.owner-guard"

    private static func accountKey(_ accountId: UUID) -> String {
        accountId.uuidString.lowercased()
    }

    /// Un moyen de présence utilisateur est-il disponible sur cet appareil ?
    static func userPresenceAvailable() -> Bool {
        let context = LAContext()
        var error: NSError?
        let ok = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        return ok
    }

    /// Libellé du moyen disponible (« Face ID », « Touch ID », « code de l'iPhone »).
    static func userPresenceLabel() -> String {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return "code de l'iPhone"
        }
        if context.biometryType == .faceID { return "Face ID" }
        if context.biometryType == .touchID { return "Touch ID" }
        return "code de l'iPhone"
    }

    /// La protection est-elle activée pour ce compte ?
    static func isBound(accountId: UUID) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey(accountId),
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationUI as String: kSecUseAuthenticationUISkip,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        // errSecInteractionNotAllowed = l'élément existe mais demande une authentification.
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    /// Active la protection : crée un secret aléatoire de 32 octets protégé par la présence
    /// de l'utilisateur. Aucune donnée n'est envoyée au serveur.
    @discardableResult
    static func bind(accountId: UUID) -> Bool {
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
            .userPresence,
            &error
        ) else { return false }

        let secret = Data((0..<32).map { _ in UInt8.random(in: 0...255) })
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey(accountId),
        ]
        SecItemDelete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = secret
        item[kSecAttrAccessControl as String] = access
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    /// Désactive la protection (révoquée immédiatement : le secret est détruit).
    static func unbind(accountId: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey(accountId),
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Demande la présence de l'utilisateur puis relit le secret scellé.
    /// Renvoie false si l'utilisateur annule, échoue, ou si la protection a été révoquée.
    static func unlock(accountId: UUID, reason: String) async -> Bool {
        let context = LAContext()
        context.localizedCancelTitle = "Annuler"
        context.localizedFallbackTitle = "Utiliser le code"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            guard ok else { return false }
        } catch {
            return false
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey(accountId),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: context,
        ]
        var item: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess
    }
}

/// Enveloppe un écran sensible.
///
/// - `gateOwnerOnly: false` (Centre OWNER) : un compte non-OWNER voit « accès réservé ».
/// - `gateOwnerOnly: true`  (Espace fondateur) : les fondateurs passent sans rien, seul le
///   compte OWNER est invité à déverrouiller **si** il a activé la protection.
struct OwnerGuard<Content: View>: View {
    var gateOwnerOnly: Bool = false
    @ViewBuilder var content: () -> Content

    @State private var roles = RoleCenter.shared
    @Environment(AppSession.self) private var session
    @State private var decision: OwnerAccessPolicy.Decision = .allowed
    @State private var unlocked = false
    @State private var busy = false
    @State private var message: String?

    private var accountId: UUID? { session.userId }

    var body: some View {
        ZStack {
            switch resolvedDecision {
            case .allowed:
                content()
            case .forbidden:
                reserved
            case .askUserPresence, .userPresenceUnavailable:
                lockScreen
            }
        }
        .task(id: session.userId) { evaluate() }
        .onChange(of: roles.isOwner) { _, _ in evaluate() }
    }

    private var resolvedDecision: OwnerAccessPolicy.Decision {
        if gateOwnerOnly && !roles.isOwner { return .allowed }
        return decision
    }

    private func evaluate() {
        guard let accountId else {
            decision = gateOwnerOnly ? .allowed : .forbidden
            return
        }
        let protected = OwnerBiometrics.isBound(accountId: accountId)
        decision = OwnerAccessPolicy.decide(
            isOwner: roles.isOwner,
            protectionEnabled: protected,
            userPresenceAvailable: OwnerBiometrics.userPresenceAvailable(),
            unlocked: unlocked
        )
    }

    private var reserved: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.fill").font(.system(size: 34)).foregroundStyle(Nova.secondary)
            Text("Accès réservé au compte OWNER").font(.headline).foregroundStyle(.white)
            Text("Cette zone n'est accessible qu'au compte propriétaire de NovaMeet. Aucune donnée n'est affichée.")
                .font(.subheadline).foregroundStyle(Nova.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NovaBackground(intensity: 0.5))
    }

    private var lockScreen: some View {
        ZStack {
            NovaBackground(intensity: 0.6)
            VStack(spacing: 16) {
                Image(systemName: "faceid")
                    .font(.system(size: 54)).foregroundStyle(Nova.cyan)
                Text("Espace fondateur verrouillé")
                    .font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                Text("Vous avez choisi de protéger cet espace avec \(OwnerBiometrics.userPresenceLabel()). Aucune 2FA n'est demandée : c'est votre appareil qui confirme votre présence, et le serveur vérifie ensuite votre rôle OWNER.")
                    .font(.subheadline).foregroundStyle(Nova.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if decision == .userPresenceUnavailable {
                    Text("Aucun Face ID ni code d'appareil n'est configuré : désactivez la protection depuis Réglages → Sécurité, ou configurez Face ID dans iOS.")
                        .font(.caption).foregroundStyle(Nova.amber)
                        .multilineTextAlignment(.center)
                }
                if let message {
                    ErrorBanner(message: message)
                }
                GradientButton(title: "Déverrouiller avec \(OwnerBiometrics.userPresenceLabel())",
                               loading: busy, enabled: decision == .askUserPresence, action: unlock)
            }
            .padding(26)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func unlock() {
        guard let accountId else { return }
        busy = true
        message = nil
        Task {
            let ok = await OwnerBiometrics.unlock(
                accountId: accountId,
                reason: "Confirmer votre présence pour ouvrir l'Espace fondateur NovaMeet"
            )
            busy = false
            if ok {
                Haptics.success()
                unlocked = true
                evaluate()
            } else {
                Haptics.error()
                message = "Déverrouillage annulé ou refusé. Réessayez quand vous le souhaitez."
            }
        }
    }
}
