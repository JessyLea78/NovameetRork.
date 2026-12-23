import SwiftUI
import AVFoundation
import UIKit
import UniformTypeIdentifiers
import Supabase
import Auth

// MARK: - Catalogue

/// The eleven story music moods. Each maps to at least one original NovaMeet track.
nonisolated enum StoryMusicCategory: String, CaseIterable, Identifiable, Sendable {
    case pop, rap, rnb, electro, rock, classique, romantique, detente, cinematique, humour, bruitages
    var id: String { rawValue }
    var label: String {
        switch self {
        case .pop: "Pop"
        case .rap: "Rap"
        case .rnb: "R&B"
        case .electro: "Électro"
        case .rock: "Rock"
        case .classique: "Classique"
        case .romantique: "Romantique"
        case .detente: "Détente"
        case .cinematique: "Cinématique"
        case .humour: "Humour"
        case .bruitages: "Bruitages"
        }
    }
    var icon: String {
        switch self {
        case .pop: "sparkles"
        case .rap: "mic.fill"
        case .rnb: "moon.stars.fill"
        case .electro: "bolt.fill"
        case .rock: "guitars.fill"
        case .classique: "pianokeys"
        case .romantique: "heart.fill"
        case .detente: "leaf.fill"
        case .cinematique: "film.fill"
        case .humour: "face.smiling.inverse"
        case .bruitages: "waveform"
        }
    }
}

/// One playable track. `license` records why NovaMeet may use it (never a commercial song without a deal).
nonisolated struct StoryMusicTrack: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artist: String
    let category: StoryMusicCategory
    let url: String
    let duration: Double
    let license: String
}

/// Where tracks come from. Today: NovaMeet originals hosted with the app.
/// A future licensed catalogue (signed contract with a music provider) plugs in as another source
/// without touching the editor, the database columns (`music_url`, `music_title`) or the viewer.
protocol StoryMusicSource: Sendable {
    var name: String { get }
    func tracks() async throws -> [StoryMusicTrack]
}

nonisolated struct NovaOriginalsSource: StoryMusicSource {
    let name = "Créations originales NovaMeet"
    private static let base = "https://vfshalqd7dzrrfyc7qzi1.rork.app/~assets/aud/"
    private static let license = "Création originale produite pour NovaMeet — utilisation libre dans l'app."

    func tracks() async throws -> [StoryMusicTrack] { Self.all }

    static let all: [StoryMusicTrack] = [
        t("pop", "Néon Sunrise", .pop, "d7c3b4b8-b6bb-49a2-9868-0f6394141565"),
        t("rap", "Bitume Nocturne", .rap, "172926da-f803-4583-bffe-dea57f79cadd"),
        t("rnb", "Velours Minuit", .rnb, "f2ac0101-a4cc-4b64-8dac-19eee1eed768"),
        t("electro", "Pulse Orbitale", .electro, "c11f5205-4628-45ef-ac08-0f2b511cc2a9"),
        t("rock", "Ampli Sauvage", .rock, "82968cbc-da98-4edd-87f2-61c4936f8217"),
        t("classique", "Prélude de Verre", .classique, "01576cfb-3e6d-4aea-a2d1-ba15982165ed"),
        t("romantique", "Lettre à Toi", .romantique, "afea91ff-8a6b-4326-a362-2d05c7a83531"),
        t("detente", "Brise Lagune", .detente, "96b424b3-42d8-42a8-b229-39cfc161f7b2"),
        t("cinematique", "Horizon Épique", .cinematique, "d691b930-f99b-46e0-9d52-f8574e35be26"),
        t("humour", "Pas de Clown", .humour, "53ce0c3f-d8a1-4169-ad1c-9340bb78e3c5"),
        t("bruitages", "Ambiance Arcade", .bruitages, "c068fd1d-fde1-476b-acfa-3853f6c7ef8e"),
    ]

    private static func t(_ id: String, _ title: String, _ c: StoryMusicCategory, _ file: String) -> StoryMusicTrack {
        StoryMusicTrack(id: "nova-\(id)", title: title, artist: "NovaMeet Originals", category: c,
                        url: base + file + ".mp3", duration: 30, license: license)
    }
}

enum StoryMusicCatalog {
    static let sources: [any StoryMusicSource] = [NovaOriginalsSource()]

    static func allTracks() async -> [StoryMusicTrack] {
        var out: [StoryMusicTrack] = []
        for s in sources { if let t = try? await s.tracks() { out += t } }
        return out
    }
}

// MARK: - Looping segment player (editor preview + story viewer)

/// Plays one segment of a track in a loop: [start, start + length].
@Observable
@MainActor
final class StoryMusicPlayer {
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var generation = 0
    private(set) var playingKey: String?
    private(set) var loading = false

    func play(url: URL, key: String, start: Double, length: Double, volume: Double) async {
        stop()
        generation += 1
        let gen = generation
        playingKey = key
        loading = true
        let asset = AVURLAsset(url: url)
        let total = (try? await asset.load(.duration).seconds) ?? 0
        guard gen == generation else { return }
        loading = false
        let s: Double
        let len: Double
        if total.isFinite, total > 0.6 {
            s = min(max(0, start), max(0, total - 0.5))
            len = max(0.5, min(length, total - s))
        } else {
            s = max(0, start); len = max(0.5, length)
        }
        MediaAudio.preparePlayback()
        // Story music mixes with the clip's own sound, so it does not take the video slot —
        // but it must silence a voice message.
        MediaAudio.pauseActiveAudio()
        let q = AVQueuePlayer()
        let range = CMTimeRange(start: CMTime(seconds: s, preferredTimescale: 600),
                                duration: CMTime(seconds: len, preferredTimescale: 600))
        looper = AVPlayerLooper(player: q, templateItem: AVPlayerItem(asset: asset), timeRange: range)
        q.volume = Float(min(max(volume, 0), 1))
        player = q
        q.play()
    }

    func setVolume(_ v: Double) { player?.volume = Float(min(max(v, 0), 1)) }
    func pause() { player?.pause() }
    func resume() {
        guard player != nil else { return }
        MediaAudio.preparePlayback()
        player?.play()
    }

    func stop() {
        generation += 1
        player?.pause()
        player?.removeAllItems()
        looper?.disableLooping()
        looper = nil
        player = nil
        playingKey = nil
        loading = false
    }
}

// MARK: - Personal sounds (voice recordings and imports)

enum PersonalSounds {
    static let maxSeconds: Double = 60

    /// Uploads an m4a into private-media/<uid>/sounds/ and records it in `user_sounds` (owner-only).
    static func save(file: URL, title: String, duration: Double, source: String) async throws {
        guard let uid = Supa.currentId else { throw NovaError("Session expirée. Reconnectez-vous.") }
        let data = try Data(contentsOf: file)
        guard data.count > 0 else { throw NovaError("Le son est vide.") }
        if data.count > 15 * 1024 * 1024 { throw NovaError("Ce son est trop lourd (15 Mo maximum).") }
        let up = try await MediaService.upload(data: data, ext: "m4a", contentType: "audio/mp4", isPrivate: true, subfolder: "sounds")
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await API.addSound(UserSoundInsert(userId: uid, title: String((clean.isEmpty ? "Mon son" : clean).prefix(60)),
                                                   path: up.path, duration: min(max(duration, 0.5), maxSeconds), source: source))
        } catch {
            await MediaService.remove(MediaRef(bucket: up.bucket, path: up.path, publicURL: nil))
            throw error
        }
    }

    /// Converts any audio file the user picked to AAC (first 60 s), so every personal sound plays everywhere.
    static func convertImport(_ source: URL) async throws -> (url: URL, duration: Double) {
        let asset = AVURLAsset(url: source)
        let total = (try? await asset.load(.duration).seconds) ?? 0
        guard total.isFinite, total > 0.3 else { throw NovaError("Impossible de lire ce fichier audio.") }
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw NovaError("Format audio non pris en charge.")
        }
        let length = min(total, maxSeconds)
        session.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: length, preferredTimescale: 600))
        session.metadataItemFilter = AVMetadataItemFilter.forSharing()
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("snd-\(UUID().uuidString).m4a")
        try await session.export(to: out, as: .m4a)
        return (out, length)
    }
}

/// Voice recorder: records only between an explicit tap on Record and a tap on Stop (60 s max).
@Observable
@MainActor
final class VoiceRecorder {
    enum Phase: Equatable { case idle, denied, recording, recorded }
    private(set) var phase: Phase = .idle
    private(set) var elapsed: Double = 0
    private(set) var level: Double = 0
    private(set) var file: URL?
    private var recorder: AVAudioRecorder?
    private var ticker: Task<Void, Never>?
    private var preview: AVAudioPlayer?
    /// Bumped by cancelPendingStart()/discard(): a start still awaiting permission must
    /// not begin recording after the user already released the hold (or left the screen).
    private var startGeneration = 0

    func cancelPendingStart() { startGeneration += 1 }

    func start() async {
        guard !CallManager.shared.isPresented else { return }
        startGeneration += 1
        let generation = startGeneration
        let granted = await PermissionGate.ensure(.microphone)
        guard granted, generation == startGeneration else { return }
        discard()
        MediaAudio.beginRecording()
        let s = AVAudioSession.sharedInstance()
        do {
            try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try s.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ]
            let r = try AVAudioRecorder(url: url, settings: settings)
            r.isMeteringEnabled = true
            guard r.record(forDuration: PersonalSounds.maxSeconds) else { throw NovaError("Enregistrement impossible.") }
            recorder = r
            file = url
            elapsed = 0
            phase = .recording
            Haptics.tap()
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(80))
                    guard let self, let r = self.recorder else { return }
                    if !r.isRecording { self.stop(); return }
                    r.updateMeters()
                    self.elapsed = r.currentTime
                    self.level = Double(max(0, min(1, (r.averagePower(forChannel: 0) + 50) / 50)))
                }
            }
        } catch {
            phase = .idle
            MediaAudio.endRecording()
            restoreSession()
        }
    }

    func stop() {
        startGeneration += 1
        ticker?.cancel(); ticker = nil
        MediaAudio.stopAudioPlayer(preview); preview = nil
        if let r = recorder {
            if r.isRecording { elapsed = r.currentTime }
            r.stop()
        }
        recorder = nil
        level = 0
        MediaAudio.endRecording()
        restoreSession()
        phase = (file != nil && elapsed >= 0.5) ? .recorded : .idle
        if phase == .idle, let f = file { try? FileManager.default.removeItem(at: f); file = nil }
        Haptics.soft()
    }

    func togglePreview() {
        if let p = preview, p.isPlaying { MediaAudio.stopAudioPlayer(p); preview = nil; return }
        guard let file else { return }
        MediaAudio.preparePlayback()
        guard let p = try? AVAudioPlayer(contentsOf: file) else { return }
        preview = p
        MediaAudio.registerAudio(p)
        p.play()
    }

    var previewing: Bool { preview?.isPlaying ?? false }

    func discard() {
        // Really stop a live recording too: previously discard() only deleted the file
        // while the recorder (and microphone) kept running.
        startGeneration += 1
        ticker?.cancel(); ticker = nil
        if let r = recorder, r.isRecording { elapsed = r.currentTime; r.stop() }
        recorder = nil
        level = 0
        MediaAudio.endRecording()
        MediaAudio.stopAudioPlayer(preview); preview = nil
        if let f = file { try? FileManager.default.removeItem(at: f) }
        file = nil
        elapsed = 0
        if phase != .denied { phase = .idle }
        restoreSession()
    }

    private func restoreSession() {
        guard !CallManager.shared.isPresented else { return }
        // Hand the session back instead of parking it on `.playback` forever: the next
        // sound re-activates it in its own category.
        MediaAudio.releasePlayback()
    }
}

// MARK: - Picker sheet

struct StoryMusicSheet: View {
    var onPick: (StoryMusicChoice, Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toast
    @State private var tab = 0
    @State private var category: StoryMusicCategory?
    @State private var tracks: [StoryMusicTrack] = []
    @State private var sounds: [UserSound] = []
    @State private var soundsLoaded = false
    @State private var soundsError: String?
    @State private var player = StoryMusicPlayer()
    @State private var recorder = VoiceRecorder()
    @State private var recordTitle = ""
    @State private var saving = false
    @State private var importing = false
    @State private var importError: String?
    @State private var pendingDelete: UserSound?

    private var shownTracks: [StoryMusicTrack] {
        guard let category else { return tracks }
        return tracks.filter { $0.category == category }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Source", selection: $tab) {
                    Text("Bibliothèque").tag(0)
                    Text("Mes sons").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16).padding(.vertical, 10)

                if tab == 0 { library } else { mySounds }
            }
            .background(Nova.bg.ignoresSafeArea())
            .navigationTitle("Musique")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(Nova.bg)
        .task { tracks = await StoryMusicCatalog.allTracks() }
        .task(id: tab) { if tab == 1 && !soundsLoaded { await loadSounds() } }
        .onDisappear { player.stop(); if recorder.phase == .recording { recorder.stop() }; recorder.discard() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            Task { await handleImport(result) }
        }
        .confirmationDialog("Supprimer ce son ?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { if let s = pendingDelete { Task { await delete(s) } } }
        } message: {
            Text("Les stories déjà publiées avec ce son le perdront.")
        }
    }

    // MARK: Library

    private var library: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("Tout", icon: "music.note.list", selected: category == nil) { category = nil }
                        ForEach(StoryMusicCategory.allCases) { c in
                            chip(c.label, icon: c.icon, selected: category == c) { category = c }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                VStack(spacing: 10) {
                    ForEach(shownTracks) { t in trackRow(t) }
                }
                .padding(.horizontal, 16)
                Text("Toutes les musiques sont des créations originales produites pour NovaMeet. Aucune musique d'un service de streaming n'est utilisée.")
                    .font(.caption).foregroundStyle(Nova.secondary)
                    .padding(.horizontal, 20).padding(.bottom, 24)
            }
            .padding(.top, 4)
        }
    }

    private func chip(_ title: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); withAnimation(.snappy) { action() } } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? .black : .white)
                .padding(.horizontal, 14).frame(height: 36)
                .background(selected ? AnyShapeStyle(Nova.cyan) : AnyShapeStyle(Nova.surface), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0 : 0.1)))
        }
        .buttonStyle(PressableStyle())
    }

    private func trackRow(_ t: StoryMusicTrack) -> some View {
        let playing = player.playingKey == t.id
        return HStack(spacing: 12) {
            Button {
                if playing { player.stop() } else if let u = URL(string: t.url) {
                    Task { await player.play(url: u, key: t.id, start: 0, length: t.duration, volume: 0.9) }
                }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [Nova.violet, Nova.pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                    if playing && player.loading { ProgressView().tint(.white) } else {
                        Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .frame(width: 52, height: 52)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(playing ? "Arrêter l'écoute" : "Écouter \(t.title)")
            VStack(alignment: .leading, spacing: 3) {
                Text(t.title).font(.body.weight(.semibold)).foregroundStyle(.white)
                Text("\(t.category.label) · \(String.clock(t.duration)) · \(t.artist)")
                    .font(.caption).foregroundStyle(Nova.secondary)
            }
            Spacer(minLength: 4)
            Button("Utiliser") {
                player.stop()
                onPick(StoryMusicChoice(title: t.title, url: t.url, path: nil), t.duration)
            }
            .font(.subheadline.weight(.bold)).foregroundStyle(.black)
            .padding(.horizontal, 14).frame(height: 34)
            .background(Nova.cyan, in: Capsule())
            .buttonStyle(PressableStyle())
        }
        .padding(10)
        .glass(18)
    }

    // MARK: My sounds

    private var mySounds: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                recorderCard
                Button { importing = true } label: {
                    Label("Importer un fichier audio", systemImage: "square.and.arrow.down")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 48).glass(16)
                }
                .buttonStyle(PressableStyle())
                .disabled(saving)
                if let importError { ErrorBanner(message: importError) }
                Text("Importez uniquement des sons que vous avez créés ou dont vous détenez les droits. Vos sons restent privés : vous seul les voyez dans cette liste.")
                    .font(.caption).foregroundStyle(Nova.secondary)

                if let soundsError { ErrorBanner(message: soundsError) }
                if soundsLoaded && sounds.isEmpty {
                    Text("Aucun son enregistré pour l'instant.")
                        .font(.subheadline).foregroundStyle(Nova.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 18)
                } else if !soundsLoaded {
                    ProgressView().tint(Nova.cyan).frame(maxWidth: .infinity).padding(.vertical, 18)
                }
                ForEach(sounds) { s in soundRow(s) }
            }
            .padding(16)
        }
    }

    private var recorderCard: some View {
        VStack(spacing: 12) {
            switch recorder.phase {
            case .denied:
                Text("L'accès au micro est refusé. Autorisez-le dans Réglages pour enregistrer votre voix.")
                    .font(.subheadline).foregroundStyle(.white).multilineTextAlignment(.center)
                Button("Ouvrir Réglages") {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                }
                .font(.subheadline.weight(.bold)).foregroundStyle(Nova.cyan)
            case .idle, .recording:
                HStack(spacing: 14) {
                    Button {
                        if recorder.phase == .recording { recorder.stop() } else { player.stop(); Task { await recorder.start() } }
                    } label: {
                        ZStack {
                            Circle().fill(recorder.phase == .recording ? Nova.danger : Nova.pink)
                                .frame(width: 58, height: 58)
                                .shadow(color: Nova.pink.opacity(0.6), radius: recorder.phase == .recording ? 6 + 14 * recorder.level : 6)
                            Image(systemName: recorder.phase == .recording ? "stop.fill" : "mic.fill")
                                .font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(CallManager.shared.isPresented)
                    .accessibilityLabel(recorder.phase == .recording ? "Arrêter l'enregistrement" : "Enregistrer ma voix")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recorder.phase == .recording ? "Enregistrement… \(String.clock(recorder.elapsed))" : "Enregistrer ma voix")
                            .font(.body.weight(.semibold)).foregroundStyle(.white)
                            .monospacedDigit()
                        Text(CallManager.shared.isPresented ? "Indisponible pendant un appel." : "Le micro ne s'active que lorsque vous touchez le bouton. 60 s maximum.")
                            .font(.caption).foregroundStyle(Nova.secondary)
                    }
                    Spacer(minLength: 0)
                }
            case .recorded:
                HStack(spacing: 12) {
                    Button { recorder.togglePreview() } label: {
                        Image(systemName: "play.circle.fill").font(.system(size: 40)).foregroundStyle(Nova.cyan)
                    }
                    .accessibilityLabel("Réécouter")
                    VStack(alignment: .leading, spacing: 6) {
                        TextField("Nom du son", text: $recordTitle)
                            .textInputAutocapitalization(.sentences)
                            .padding(.horizontal, 12).frame(height: 40)
                            .background(Nova.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(.white)
                        Text("Durée \(String.clock(recorder.elapsed))").font(.caption).foregroundStyle(Nova.secondary)
                    }
                }
                HStack(spacing: 10) {
                    Button("Supprimer") { recorder.discard(); recordTitle = "" }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.danger)
                        .frame(maxWidth: .infinity).frame(height: 44).glass(14)
                    GradientButton(title: "Enregistrer", loading: saving, enabled: !saving) {
                        Task { await saveRecording() }
                    }
                }
            }
        }
        .padding(14)
        .glass(20, glow: recorder.phase == .recording)
    }

    private func soundRow(_ s: UserSound) -> some View {
        let key = "sound-\(s.id)"
        let playing = player.playingKey == key
        return HStack(spacing: 12) {
            Button {
                if playing { player.stop(); return }
                Task {
                    do {
                        let url = try await MediaURLStore.shared.url(for: MediaRef(bucket: Supa.privateBucket, path: s.path, publicURL: nil))
                        await player.play(url: url, key: key, start: 0, length: s.duration ?? 60, volume: 1)
                    } catch { toast.error(error) }
                }
            } label: {
                Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 36)).foregroundStyle(Nova.cyan)
            }
            .accessibilityLabel(playing ? "Arrêter" : "Écouter \(s.title)")
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).font(.body.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                Text("\(s.source == "import" ? "Importé" : "Voix") · \(String.clock(s.duration ?? 0))")
                    .font(.caption).foregroundStyle(Nova.secondary)
            }
            Spacer(minLength: 4)
            Button { pendingDelete = s } label: {
                Image(systemName: "trash").font(.system(size: 16, weight: .semibold)).foregroundStyle(Nova.danger)
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel("Supprimer \(s.title)")
            Button("Utiliser") {
                player.stop()
                onPick(StoryMusicChoice(title: s.title, url: nil, path: s.path, volume: 1), s.duration ?? 60)
            }
            .font(.subheadline.weight(.bold)).foregroundStyle(.black)
            .padding(.horizontal, 14).frame(height: 34)
            .background(Nova.cyan, in: Capsule())
            .buttonStyle(PressableStyle())
        }
        .padding(10)
        .glass(18)
    }

    // MARK: Actions

    private func loadSounds() async {
        do {
            sounds = try await API.mySounds()
            soundsError = nil
        } catch {
            soundsError = friendlyMessage(error)
        }
        soundsLoaded = true
    }

    private func saveRecording() async {
        guard let file = recorder.file else { return }
        saving = true
        defer { saving = false }
        do {
            try await PersonalSounds.save(file: file, title: recordTitle, duration: recorder.elapsed, source: "recording")
            recorder.discard()
            recordTitle = ""
            Haptics.success()
            toast.show("Son enregistré dans Mes sons.")
            await loadSounds()
        } catch {
            toast.error(error)
        }
    }

    private func handleImport(_ result: Result<URL, Error>) async {
        importError = nil
        guard case .success(let url) = result else { return }
        saving = true
        defer { saving = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let converted = try await PersonalSounds.convertImport(url)
            defer { try? FileManager.default.removeItem(at: converted.url) }
            let name = url.deletingPathExtension().lastPathComponent
            try await PersonalSounds.save(file: converted.url, title: name, duration: converted.duration, source: "import")
            Haptics.success()
            toast.show(converted.duration >= PersonalSounds.maxSeconds ? "Son importé (60 premières secondes)." : "Son importé.")
            await loadSounds()
        } catch {
            importError = "Import impossible : \(friendlyMessage(error))"
        }
    }

    private func delete(_ s: UserSound) async {
        pendingDelete = nil
        if player.playingKey == "sound-\(s.id)" { player.stop() }
        do {
            try await API.deleteSound(s)
            withAnimation { sounds.removeAll { $0.id == s.id } }
            Haptics.success()
        } catch {
            toast.error(error)
        }
    }
}

// MARK: - Editor panel

/// Music + timing controls shown under a story in the editor.
struct StoryMusicPanel: View {
    let music: StoryMusicChoice?
    let trackLength: Double
    let isVideo: Bool
    let videoDuration: Double
    @Binding var start: Double
    @Binding var volume: Double
    @Binding var originalVolume: Double
    @Binding var photoSeconds: Double
    @Binding var trimStart: Double
    @Binding var trimEnd: Double
    var onChangeMusic: () -> Void
    var onRemoveMusic: () -> Void

    private var clipLength: Double {
        if isVideo { return max(1, trimEnd - trimStart) }
        return photoSeconds == 0 ? max(1, trackLength - start) : photoSeconds
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let music {
                HStack(spacing: 10) {
                    Image(systemName: "music.note").foregroundStyle(Nova.cyan)
                    Text(music.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    Spacer()
                    Button("Changer", action: onChangeMusic).font(.caption.weight(.bold)).foregroundStyle(Nova.cyan)
                    Button(action: onRemoveMusic) {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Nova.secondary)
                    }
                    .accessibilityLabel("Retirer la musique")
                }
                if trackLength > clipLength + 0.5 {
                    row("Extrait", value: "\(String.clock(start)) – \(String.clock(min(trackLength, start + clipLength)))") {
                        Slider(value: $start, in: 0...max(0.1, trackLength - clipLength), step: 0.5).tint(Nova.cyan)
                    }
                }
                row("Musique", value: "\(Int(volume * 100)) %") {
                    Slider(value: $volume, in: 0...1).tint(Nova.pink)
                }
            }
            if isVideo {
                if music != nil {
                    row("Son original", value: "\(Int(originalVolume * 100)) %") {
                        Slider(value: $originalVolume, in: 0...1).tint(Nova.blue)
                    }
                }
                if videoDuration > 1.5 {
                    row("Début", value: String.clock(trimStart)) {
                        Slider(value: Binding(get: { trimStart }, set: { trimStart = min($0, trimEnd - 1) }),
                               in: 0...max(0.1, videoDuration - 1), step: 0.1).tint(Nova.amber)
                    }
                    row("Fin", value: "\(String.clock(trimEnd)) · \(String.clock(trimEnd - trimStart))") {
                        Slider(value: Binding(get: { trimEnd }, set: { trimEnd = max($0, trimStart + 1) }),
                               in: 1...max(1.1, videoDuration), step: 0.1).tint(Nova.amber)
                    }
                }
            } else {
                HStack {
                    Text("Durée").font(.caption.weight(.semibold)).foregroundStyle(Nova.secondary)
                    Picker("Durée", selection: $photoSeconds) {
                        ForEach(StoryPhotoDurationPolicy.choices, id: \.self) { seconds in
                            Text(seconds == 0 ? "Manuel" : "\(Int(seconds)) s").tag(seconds)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
        .padding(12)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.08)))
        .padding(.horizontal, 16)
    }

    private func row<C: View>(_ label: String, value: String, @ViewBuilder _ control: () -> C) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(Nova.secondary)
                .frame(width: 82, alignment: .leading)
            control()
            Text(value).font(.caption.monospacedDigit()).foregroundStyle(.white)
                .frame(minWidth: 52, alignment: .trailing)
        }
    }
}
