import AVFoundation
import Foundation

/// Central audio-session and playback ownership for every non-call video/voice sound.
///
/// Why this exists: the call stack (CallKit/WebRTC, `Calls/`) and LIVE configure the shared
/// `AVAudioSession` as `.playAndRecord` in `voiceChat`/`videoChat` mode, and the voice recorder
/// as `.playAndRecord` too. If that category is left behind, a gallery video preview plays
/// through the earpiece at call volume/EQ ("son anormal"), while the same file sounds normal
/// on another phone. `preparePlayback()` therefore forces `.playback`/`moviePlayback`
/// (speaker/headphones, silent switch ignored, no `defaultToSpeaker`) — except while a call,
/// a LIVE or an actual recording owns the session, where it must not touch anything.
///
/// A single playback registry also guarantees one audible player at a time: registering a
/// video pauses the previous video and any voice message, and vice versa. `StoryMusicPlayer`
/// (an `AVQueuePlayer`) is intentionally *not* registered as a video: story music is mixed
/// with the clip's own sound; it only pauses an active voice message.
@MainActor
enum MediaAudio {
    /// The video player currently allowed to make sound (weak: views own their players).
    private(set) static weak var activePlayer: AVPlayer?
    /// The voice-message/preview audio player currently allowed to make sound.
    private(set) static weak var activeAudioPlayer: AVAudioPlayer?
    /// True only between VoiceRecorder.start() succeeding and stop()/discard().
    private(set) static var recordingActive = false

    /// A 1:1 call (`Calls/`, read-only here) or a LIVE owns the audio session.
    /// LIVE has no shared engine instance, but both stacks configure
    /// `.playAndRecord` + `voiceChat`/`videoChat`, which is also the stuck-session signature.
    static var callOrLiveActive: Bool {
        if CallManager.shared.isPresented { return true }
        let s = AVAudioSession.sharedInstance()
        return s.category == .playAndRecord && (s.mode == .voiceChat || s.mode == .videoChat)
    }

    /// Prepares the session for audible video/voice playback. No-op during a call/LIVE/recording.
    static func preparePlayback() {
        guard !callOrLiveActive, !recordingActive else { return }
        let s = AVAudioSession.sharedInstance()
        do {
            // Covers the stuck `.playAndRecord` (voice recorder / camera leftovers) case:
            // unlike the old ChatAudio guard, we now switch *away* from it when no call/LIVE
            // is actually running — that leftover was the muffled-preview bug.
            try s.setCategory(.playback, mode: .moviePlayback, options: [])
            try s.setActive(true)
        } catch {
            print("[NovaMeet] MediaAudio.preparePlayback failed: \(error)")
        }
    }

    /// Gives `player` the audible slot: pauses the previous video and any voice message.
    static func register(_ player: AVPlayer) {
        preparePlayback()
        if activePlayer !== player { activePlayer?.pause() }
        activeAudioPlayer?.stop()
        activeAudioPlayer = nil
        activePlayer = player
    }

    /// Gives `player` the audible slot: pauses any video and the previous voice player.
    static func registerAudio(_ player: AVAudioPlayer) {
        preparePlayback()
        activePlayer?.pause()
        if activeAudioPlayer !== player { activeAudioPlayer?.stop() }
        activeAudioPlayer = player
    }

    /// Pauses/stops a voice player without giving the slot to anyone else (story music mix).
    static func pauseActiveAudio() {
        activeAudioPlayer?.stop()
        activeAudioPlayer = nil
    }

    /// Full teardown of a video player: pause, detach its item, release the session if it
    /// owned the audible slot and nothing else (call/LIVE/recording/new player) needs it.
    static func stopPlayer(_ player: AVPlayer?) {
        guard let player else { return }
        player.pause()
        player.replaceCurrentItem(with: nil)
        if activePlayer === player {
            activePlayer = nil
            releasePlayback()
        }
    }

    /// Full teardown of a voice/preview player.
    static func stopAudioPlayer(_ player: AVAudioPlayer?) {
        guard let player else { return }
        player.stop()
        if activeAudioPlayer === player {
            activeAudioPlayer = nil
            releasePlayback()
        }
    }

    /// Stops whatever is currently audible (e.g. leaving a conversation).
    static func stopAllPlayback() {
        stopPlayer(activePlayer)
        stopAudioPlayer(activeAudioPlayer)
    }

    /// Deactivates the session (notifying other apps) only when nothing else owns audio:
    /// no active player, no recording, and no call/LIVE.
    static func releasePlayback() {
        guard !callOrLiveActive, !recordingActive, activePlayer == nil, activeAudioPlayer == nil else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Marks an actual microphone recording as owning the session (VoiceRecorder only).
    static func beginRecording() {
        guard !callOrLiveActive else { return }
        // A recording never overlaps playback: silence the audible slot first.
        activePlayer?.pause()
        activeAudioPlayer?.stop()
        activePlayer = nil
        activeAudioPlayer = nil
        recordingActive = true
    }

    static func endRecording() {
        recordingActive = false
    }
}
