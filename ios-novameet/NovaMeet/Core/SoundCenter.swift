import AVFoundation
import Foundation
import Supabase
import UIKit

/// NovaMeet's own short sounds (bundled .caf files) and the user's sound preferences.
/// In-app sounds use the ambient audio category, so the silent switch mutes them.
/// The "messages" and "invites" preferences are mirrored on the server so push alerts follow them.
@Observable
final class SoundCenter {
    static let shared = SoundCenter()

    enum Sound: String {
        case ring = "nova_ring"
        case message = "nova_message"
        case social = "nova_social"
        case invite = "nova_invite"
    }

    var enabled: Bool { didSet { save("sound.enabled", enabled) } }
    var social: Bool { didSet { save("sound.social", social) } }
    var messages: Bool { didSet { save("sound.messages", messages) } }
    var calls: Bool { didSet { save("sound.calls", calls) } }
    var invites: Bool { didSet { save("sound.invites", invites) } }
    /// NovaGames effects (synthesised on the device by `GameSFX`).
    var games: Bool { didSet { save("sound.games", games) } }

    /// Conversation currently on screen: no message sound for it.
    @ObservationIgnored var openConversation: UUID?

    @ObservationIgnored private var players: [Sound: AVAudioPlayer] = [:]
    @ObservationIgnored private var ringPlayer: AVAudioPlayer?
    @ObservationIgnored private var lastPlayed: [Sound: Date] = [:]

    private init() {
        let d = UserDefaults.standard
        func read(_ key: String) -> Bool { d.object(forKey: key) as? Bool ?? true }
        enabled = read("sound.enabled")
        social = read("sound.social")
        messages = read("sound.messages")
        calls = read("sound.calls")
        invites = read("sound.invites")
        games = read("sound.games")
    }

    private func save(_ key: String, _ value: Bool) {
        UserDefaults.standard.set(value, forKey: key)
    }

    private func allowed(_ sound: Sound) -> Bool {
        guard enabled else { return false }
        switch sound {
        case .ring: return calls
        case .message: return messages
        case .social: return social
        case .invite: return invites
        }
    }

    /// Plays a short sound once (throttled so a burst of events never stacks sounds).
    @MainActor func play(_ sound: Sound) {
        guard allowed(sound), UIApplicationStateProbe.isActive else { return }
        if let last = lastPlayed[sound], Date().timeIntervalSince(last) < 1.2 { return }
        lastPlayed[sound] = Date()
        guard ringPlayer == nil else { return }
        prepareAmbient()
        let player = players[sound] ?? makePlayer(sound)
        players[sound] = player
        player?.currentTime = 0
        player?.play()
    }

    /// Plays a sound for the settings screen, whatever the preferences.
    func preview(_ sound: Sound) {
        guard ringPlayer == nil else { return }
        prepareAmbient()
        let player = players[sound] ?? makePlayer(sound)
        players[sound] = player
        player?.currentTime = 0
        player?.play()
    }

    /// Looping ringtone for incoming calls shown without CallKit.
    func startRing() {
        guard allowed(.ring), ringPlayer == nil, let player = makePlayer(.ring) else { return }
        prepareAmbient()
        player.numberOfLoops = -1
        player.play()
        ringPlayer = player
    }

    func stopRing() {
        ringPlayer?.stop()
        ringPlayer = nil
    }

    private func makePlayer(_ sound: Sound) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: sound.rawValue, withExtension: "caf") else { return nil }
        let p = try? AVAudioPlayer(contentsOf: url)
        p?.volume = sound == .ring ? 0.9 : 0.6
        p?.prepareToPlay()
        return p
    }

    /// Never takes over a running call's audio session.
    private func prepareAmbient() {
        let session = AVAudioSession.sharedInstance()
        guard session.category != .playAndRecord else { return }
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)
    }

    /// Mirrors the preferences that push alerts must follow.
    func syncToServer() {
        let msg = enabled && messages
        let inv = enabled && invites
        let client = Supa.base
        Task {
            struct Body: Encodable { let sound_messages: Bool; let sound_invites: Bool }
            guard let uid = client.auth.currentUser?.id else { return }
            _ = try? await client.from("private_profiles")
                .update(Body(sound_messages: msg, sound_invites: inv))
                .eq("id", value: uid.uuidString).execute()
        }
    }
}

enum UIApplicationStateProbe {
    @MainActor static var isActive: Bool { UIApplication.shared.applicationState == .active }
}
