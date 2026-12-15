import SwiftUI
import GameKit
import UIKit
import Observation

/// Optional Game Center layer. NovaMeet accounts and Supabase multiplayer stay the source of truth:
/// Game Center only mirrors best scores to leaderboards and unlocks achievements.
/// Everything fails silently while the leaderboards / achievements are not created in App Store Connect.
///
/// Identifiers to create in App Store Connect (Game Center):
/// - Leaderboards (classic, best score): novameet.best.snake, novameet.best.2048, novameet.best.memory,
///   novameet.best.quiz, novameet.best.hangman
/// - Achievements: novameet.win.first, novameet.win.online, novameet.win.<room key> for each game
///   (e.g. novameet.win.crazy_eights, novameet.win.novacolor, novameet.win.dominoes)
@Observable
final class GameCenterManager {
    static let shared = GameCenterManager()

    private(set) var isAuthenticated = false
    private(set) var playerName: String?
    private(set) var unavailable: String?
    private var started = false

    var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "gc.enabled") }
        set { UserDefaults.standard.set(newValue, forKey: "gc.enabled") }
    }

    private init() {}

    /// Called at launch: signs in silently only if the user opted in before.
    func resumeIfEnabled() {
        if enabled { authenticate() }
    }

    func authenticate() {
        enabled = true
        guard !started else { return }
        started = true
        GKLocalPlayer.local.authenticateHandler = { [weak self] controller, error in
            guard let self else { return }
            if let controller {
                Self.topController()?.present(controller, animated: true)
                return
            }
            self.isAuthenticated = GKLocalPlayer.local.isAuthenticated
            self.playerName = self.isAuthenticated ? GKLocalPlayer.local.displayName : nil
            self.unavailable = error.map { _ in "Game Center n'est pas disponible pour le moment." }
            if let error { print("[NovaMeet] Game Center: \(error.localizedDescription)") }
        }
    }

    func disable() {
        enabled = false
    }

    func submit(score: Int, for kind: GameKind) {
        guard enabled, isAuthenticated, let key = kind.scoreKey, score > 0 else { return }
        GKLeaderboard.submitScore(score, context: 0, player: GKLocalPlayer.local,
                                  leaderboardIDs: ["novameet.best.\(key)"]) { error in
            if let error { print("[NovaMeet] leaderboard: \(error.localizedDescription)") }
        }
    }

    func reportWin(_ kind: GameKind, online: Bool = false) {
        guard enabled, isAuthenticated else { return }
        var ids = ["novameet.win.first", "novameet.win.\(kind.roomKey ?? kind.rawValue)"]
        if online { ids.append("novameet.win.online") }
        let achievements = ids.map { id -> GKAchievement in
            let a = GKAchievement(identifier: id)
            a.percentComplete = 100
            a.showsCompletionBanner = true
            return a
        }
        GKAchievement.report(achievements) { error in
            if let error { print("[NovaMeet] achievements: \(error.localizedDescription)") }
        }
    }

    func showDashboard() {
        guard isAuthenticated else { authenticate(); return }
        let vc = GKGameCenterViewController(state: .dashboard)
        vc.gameCenterDelegate = GameCenterDismisser.shared
        Self.topController()?.present(vc, animated: true)
    }

    private static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

final class GameCenterDismisser: NSObject, GKGameCenterControllerDelegate {
    static let shared = GameCenterDismisser()
    nonisolated func gameCenterViewControllerDidFinish(_ gameCenterViewController: GKGameCenterViewController) {
        Task { @MainActor in gameCenterViewController.dismiss(animated: true) }
    }
}

/// Optional Game Center row for the games hub.
struct GameCenterRow: View {
    @State private var gc = GameCenterManager.shared

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trophy.circle.fill").font(.system(size: 28)).foregroundStyle(Nova.amber)
            VStack(alignment: .leading, spacing: 2) {
                Text("Game Center").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                Text(subtitle).font(.caption).foregroundStyle(Nova.secondary).lineLimit(2)
            }
            Spacer()
            if gc.isAuthenticated && gc.enabled {
                Button("Ouvrir") { Haptics.tap(); gc.showDashboard() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan)
                Button { Haptics.tap(); gc.disable() } label: { Image(systemName: "xmark.circle.fill") }
                    .foregroundStyle(Nova.secondary).accessibilityLabel("Désactiver Game Center")
            } else {
                Button(gc.enabled ? "Connexion…" : "Activer") { Haptics.tap(); gc.authenticate() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan)
            }
        }
        .padding(14)
        .glass(20)
    }

    private var subtitle: String {
        if let u = gc.unavailable, gc.enabled, !gc.isAuthenticated { return u }
        if gc.isAuthenticated && gc.enabled { return "Connecté : \(gc.playerName ?? "joueur") · records et succès" }
        return "Facultatif : vos records et succès sur Game Center. Votre compte NovaMeet reste inchangé."
    }
}
