import Foundation
import UIKit
import PushKit
import UserNotifications
import Supabase

/// Registers this device for push (APNs for messages and missed calls, PushKit VoIP for incoming calls)
/// and stores the tokens on the server. Sending is done by the `push` edge function, which stays
/// inactive until the APNs key is configured on the server.
@Observable
final class PushCenter: NSObject {
    static let shared = PushCenter()

    /// Destination du dernier tap sur notification push, consommée une seule fois par
    /// MainTabView (session prête, arbre monté) puis vidée. Un seul emplacement : un tap
    /// écrase le précédent au lieu de laisser trois destinations indépendantes se rejouer.
    var pendingDeepLink: PendingDeepLink?

    @ObservationIgnored private var apnsToken: String?
    @ObservationIgnored private var voipToken: String?
    @ObservationIgnored private var voipRegistry: PKPushRegistry?
    @ObservationIgnored private var active = false

    /// Called at launch: a VoIP push can wake the app before anyone is signed in on screen.
    func bootstrap(voip: Bool) {
        UNUserNotificationCenter.current().delegate = self
        if voip { registerVoIP() }
    }

    /// Called after sign-in.
    func activate(voip: Bool) {
        active = true
        if voip { registerVoIP() } else { voipRegistry?.desiredPushTypes = []; voipRegistry = nil }
        Task {
            let center = UNUserNotificationCenter.current()
            if await center.notificationSettings().authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            }
            UIApplication.shared.registerForRemoteNotifications()
            await upload()
        }
    }

    private func registerVoIP() {
        guard voipRegistry == nil else { return }
        let registry = PKPushRegistry(queue: .main)
        registry.delegate = self
        registry.desiredPushTypes = [.voIP]
        voipRegistry = registry
    }

    func didRegister(apns token: Data) {
        apnsToken = token.map { String(format: "%02x", $0) }.joined()
        Task { await upload() }
    }

    private func upload() async {
        guard active, Supa.auth.currentUser != nil else { return }
        if let apnsToken {
            do { try await API.registerPushToken(apnsToken, kind: "apns") }
            catch { print("[NovaMeet] apns token upload failed: \(error)") }
        }
        if let voipToken {
            do { try await API.registerPushToken(voipToken, kind: "voip") }
            catch { print("[NovaMeet] voip token upload failed: \(error)") }
        }
    }

    /// On sign-out the device stops receiving this account's notifications.
    func signOut() async {
        active = false
        pendingDeepLink = nil
        let tokens = [apnsToken, voipToken].compactMap { $0 }
        guard !tokens.isEmpty else { return }
        _ = try? await Supa.client.from("push_tokens").delete().in("token", values: tokens).execute()
    }
}

extension PushCenter: PKPushRegistryDelegate {
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didUpdate pushCredentials: PKPushCredentials, for type: PKPushType) {
        let hex = pushCredentials.token.map { String(format: "%02x", $0) }.joined()
        MainActor.assumeIsolated {
            voipToken = hex
            Task { await upload() }
        }
    }

    nonisolated func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload,
                                  for type: PKPushType, completion: @escaping () -> Void) {
        let dict = payload.dictionaryPayload
        let callId = (dict["call_id"] as? String).flatMap(UUID.init(uuidString:)) ?? UUID()
        let name = dict["caller_name"] as? String ?? "NovaMeet"
        let video = dict["video"] as? Bool ?? false
        MainActor.assumeIsolated {
            CallManager.shared.reportIncomingFromPush(callId: callId, callerName: name, video: video, completion: completion)
        }
    }

    nonisolated func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {}
}

extension PushCenter: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // In the foreground the app plays its own sound (once, and not for the chat on screen).
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        // Ne modifie QUE ce delegate UNUserNotificationCenter : le PushKit/WebRTC ci-dessus est inchangé.
        // La destination est mise en attente ici ; elle n'est consommée que lorsque la session est
        // prête et MainTabView montée (cf. RootView), jamais rejouée (id unique par tap, vidé à la consommation).
        let info = response.notification.request.content.userInfo
        func uuid(_ key: String) -> UUID? { (info[key] as? String).flatMap(UUID.init(uuidString:)) }
        let link = PendingDeepLink(
            id: UUID(),
            kind: info["type"] as? String,
            conversationId: uuid("conversation_id"),
            senderId: uuid("sender_id"),
            postId: uuid("post_id"),
            channelId: uuid("channel_id"),
            matchId: uuid("match_id"),
            roomId: uuid("room_id"),
            liveId: uuid("live_id"),
            founderInvitationId: uuid("founder_invitation_id"),
            actorId: uuid("actor_id"),
            notificationId: uuid("notification_id"),
            recipientId: uuid("recipient_id")
        )
        // Payload sans destination exploitable : ne rien mettre en attente.
        guard link.conversationId != nil || link.matchId != nil || link.roomId != nil
            || link.postId != nil || link.channelId != nil || link.liveId != nil
            || (["founder_invitation", "founder_accepted", "founder_refused"].contains(link.kind ?? "")
                && link.founderInvitationId != nil) else { return }
        await MainActor.run { PushCenter.shared.pendingDeepLink = link }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Creating the call manager sets up CallKit before any VoIP push is delivered.
        let calls = CallManager.shared
        PushCenter.shared.bootstrap(voip: calls.useCallKit)
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushCenter.shared.didRegister(apns: deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("[NovaMeet] APNs registration failed: \(error)")
    }
}
