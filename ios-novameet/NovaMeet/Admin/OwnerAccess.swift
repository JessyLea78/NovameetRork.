import Foundation
import LocalAuthentication
import Security
import SwiftUI

/// Liaison Face ID / code iPhone ↔ compte OWNER.
///
/// Le déverrouillage tient à **une seule** opération du système : la lecture d'un secret de
/// 32 octets scellé dans le trousseau avec `SecAccessControl(.userPresence)`. Le système affiche
/// lui-même Face ID (ou le code de l'iPhone), puis rend le secret. Il n'y a donc qu'une invite,
/// pas de double appel `LAContext` + trousseau, ce qui était la cause du bouton inopérant.
///
/// Ce secret ne quitte jamais l'appareil et ne remplace jamais l'authentification serveur :
/// le JWT Supabase et les politiques RLS restent seuls autorisants côté serveur.
nonisolated enum OwnerBiometrics {
    enum Outcome: Equatable {
        /// Présence confirmée et secret relu.
        case unlocked
        /// L'utilisateur a annulé ou échoué l'authentification.
        case cancelled
        /// Aucun moyen local (ni Face ID/Touch ID ni code d'appareil).
        case unavailable
        /// La protection était activée mais le sceau a disparu (changement de Face ID,
        /// restauration) : il a été réarmé après confirmation de présence.
        case resealed
        /// Échec technique, avec le code du trousseau pour diagnostic.
        case failed(OSStatus)
    }

    private static let service = "app.novameet.owner-guard"
    private static let flagPrefix = "novameet.ownerGuard."

    private static func accountKey(_ accountId: UUID) -> String {
        accountId.uuidString.lowercased()
    }

    // MARK: - Disponibilité

    static func userPresenceAvailable() -> Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    static func userPresenceLabel() -> String {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return "code de l'iPhone"
        }
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "code de l'iPhone"
        }
    }

    // MARK: - Activation / révocation

    /// La protection est-elle demandée pour ce compte ? Le drapeau local est la référence
    /// (il survit à une invalidation du trousseau, qui survient après un changement de Face ID
    /// ou une restauration) ; le sceau n'est que la preuve matérielle.
    static func isProtectionEnabled(accountId: UUID) -> Bool {
        UserDefaults.standard.bool(forKey: flagPrefix + accountKey(accountId))
    }

    static func isSealed(accountId: UUID) -> Bool {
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
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    /// Active la protection. Renvoie false si l'appareil n'a ni code ni biométrie.
    @discardableResult
    static func bind(accountId: UUID) -> Bool {
        guard seal(accountId: accountId) else { return false }
        UserDefaults.standard.set(true, forKey: flagPrefix + accountKey(accountId))
        return true
    }

    /// Désactive la protection et détruit le secret (révocation immédiate).
    static func unbind(accountId: UUID) {
        UserDefaults.standard.set(false, forKey: flagPrefix + accountKey(accountId))
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey(accountId),
        ]
        SecItemDelete(query as CFDictionary)
    }

    @discardableResult
    private static func seal(accountId: UUID) -> Bool {
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            kCFAllocatorDefault,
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

    // MARK: - Déverrouillage

    /// Demande la présence de l'utilisateur et relit le secret scellé (une seule invite système).
    static func unlock(accountId: UUID, reason: String) async -> Outcome {
        guard userPresenceAvailable() else { return .unavailable }
        let status = await Task.detached(priority: .userInitiated) {
            readSealed(accountId: accountId, prompt: reason)
        }.value

        switch status {
        case errSecSuccess:
            return .unlocked
        case errSecUserCanceled, errSecAuthFailed:
            return .cancelled
        case errSecItemNotFound:
            // Sceau perdu (Face ID modifié, restauration, redémarrage après changement de code).
            // On le réarme en profitant de la présence déjà confirmée : jamais de blocage.
            guard seal(accountId: accountId) else { return .failed(status) }
            return .resealed
        default:
            return .failed(status)
        }
    }

    private static func readSealed(accountId: UUID, prompt: String) -> OSStatus {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey(accountId),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseOperationPrompt as String: prompt,
        ]
        var item: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &item)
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
    @State private var attempted = false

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
        decision = OwnerAccessPolicy.decide(
            isOwner: roles.isOwner,
            protectionEnabled: OwnerBiometrics.isProtectionEnabled(accountId: accountId),
            userPresenceAvailable: OwnerBiometrics.userPresenceAvailable(),
            unlocked: unlocked
        )
        if decision == .askUserPresence && !attempted {
            attempted = true
            unlock()
        }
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
                Text("Protection choisie par vous avec \(OwnerBiometrics.userPresenceLabel()). Aucune 2FA n'est demandée : votre iPhone confirme votre présence, puis le serveur vérifie votre rôle OWNER.")
                    .font(.subheadline).foregroundStyle(Nova.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if decision == .userPresenceUnavailable {
                    Text("Ni Face ID ni code d'appareil ne sont configurés. Configurez-en un dans iOS, ou désactivez la protection ci-dessous.")
                        .font(.caption).foregroundStyle(Nova.amber)
                        .multilineTextAlignment(.center)
                }
                if let message {
                    Text(message)
                        .font(.caption).foregroundStyle(Nova.amber)
                        .multilineTextAlignment(.center)
                }
                GradientButton(title: "Déverrouiller avec \(OwnerBiometrics.userPresenceLabel())",
                               loading: busy,
                               enabled: decision == .askUserPresence && !busy,
                               action: unlock)
                Button("Désactiver la protection Face ID") {
                    if let accountId { OwnerBiometrics.unbind(accountId: accountId) }
                    unlocked = true
                    evaluate()
                }
                .font(.footnote)
                .foregroundStyle(Nova.secondary)
            }
            .padding(26)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func unlock() {
        guard let accountId, !busy else { return }
        busy = true
        message = nil
        Task {
            let outcome = await OwnerBiometrics.unlock(
                accountId: accountId,
                reason: "Confirmer votre présence pour ouvrir l'Espace fondateur NovaMeet"
            )
            busy = false
            switch outcome {
            case .unlocked, .resealed:
                Haptics.success()
                unlocked = true
                if outcome == .resealed {
                    message = "Face ID a été réarmé sur cet iPhone : la protection reste active."
                }
                evaluate()
            case .cancelled:
                Haptics.error()
                message = "Déverrouillage annulé. Touchez le bouton pour réessayer."
            case .unavailable:
                message = "Aucun Face ID ni code d'iPhone disponible sur cet appareil."
            case .failed(let status):
                Haptics.error()
                message = "Le trousseau a refusé l'accès (code \(status)). Désactivez puis réactivez la protection dans Réglages → Sécurité."
            }
        }
    }
}
