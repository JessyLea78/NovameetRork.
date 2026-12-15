import SwiftUI
import Supabase
import Realtime

/// Online status: a heartbeat every 30 s while the app is in the foreground, an explicit
/// "offline" when it leaves. The server keeps one row per user (no history), forgets it after
/// 75 s without a ping, and only reveals it to friends / conversation partners who are not blocked.
@Observable
final class PresenceCenter {
    static let shared = PresenceCenter()

    private(set) var online: Set<UUID> = []
    private var watched: [String: Set<UUID>] = [:]
    private var heartbeat: Task<Void, Never>?
    private var poller: Task<Void, Never>?

    func isOnline(_ id: UUID?) -> Bool { id.map { online.contains($0) } ?? false }

    /// Called when the app becomes active.
    func goOnline() {
        heartbeat?.cancel()
        heartbeat = Task {
            while !Task.isCancelled {
                await API.presencePing(online: true)
                try? await Task.sleep(for: .seconds(30))
            }
        }
        startPolling()
    }

    /// Called when the app goes to the background or the user signs out.
    func goOffline() {
        heartbeat?.cancel(); heartbeat = nil
        poller?.cancel(); poller = nil
        Task { await API.presencePing(online: false) }
    }

    /// Screens declare the people whose dot they show; the union is refreshed every 20 s.
    func watch(_ ids: [UUID], key: String) {
        watched[key] = Set(ids)
        Task { await refresh() }
        if poller == nil && heartbeat != nil { startPolling() }
    }

    func unwatch(key: String) { watched[key] = nil }

    func refresh() async {
        let ids = Array(watched.values.reduce(into: Set<UUID>()) { $0.formUnion($1) })
        guard !ids.isEmpty else { online = []; return }
        if let fresh = try? await API.onlineAmong(ids), fresh != online { online = fresh }
    }

    private func startPolling() {
        poller?.cancel()
        poller = Task {
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }
}

/// Green dot shown on an avatar only when the person is really active right now. Never red.
struct OnlineDot: View {
    let userId: UUID?
    var size: CGFloat = 12
    var body: some View {
        if PresenceCenter.shared.isOnline(userId) {
            Circle()
                .fill(Nova.mint)
                .frame(width: size, height: size)
                .overlay(Circle().strokeBorder(Nova.bg, lineWidth: size / 5))
                .shadow(color: Nova.mint.opacity(0.6), radius: 4)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel("En ligne")
        }
    }
}

nonisolated struct TypingSignal: Codable, Sendable { let on: Bool }

/// "Is typing…" over a private Realtime broadcast channel `typing:<conversation>`.
/// Only conversation members who are not blocked may join (database policy). It carries a
/// boolean only, never the text; we send at most one signal every 3 s and the indicator expires
/// on its own after 5 s without news.
@Observable
final class TypingChannel {
    private(set) var otherTyping = false
    private let conversationId: UUID
    private var channel: RealtimeChannelV2?
    private var lastSent: Date = .distantPast
    private var sentOn = false
    private var expiry: Task<Void, Never>?

    init(conversationId: UUID) { self.conversationId = conversationId }

    func run() async {
        let ch = Supa.base.channel("typing:\(conversationId.uuidString.lowercased())") {
            $0.isPrivate = true
            $0.broadcast.receiveOwnBroadcasts = false
        }
        channel = ch
        let stream = ch.broadcastStream(event: "typing")
        do { try await ch.subscribeWithError() } catch {
            print("[NovaMeet] typing channel unavailable: \(error)")
            channel = nil
            return
        }
        for await message in stream {
            let on = message["payload"]?.objectValue?["on"]?.boolValue ?? false
            received(on)
        }
        await stop()
    }

    func stop() async {
        expiry?.cancel()
        otherTyping = false
        if let channel {
            if sentOn { try? await channel.broadcast(event: "typing", message: TypingSignal(on: false)) }
            await channel.unsubscribe()
        }
        channel = nil
    }

    /// Call on every edit of the draft. Rate-limited.
    func draftChanged(_ text: String) {
        let typing = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if typing {
            guard Date().timeIntervalSince(lastSent) >= 3 else { return }
            send(true)
        } else if sentOn {
            send(false)
        }
    }

    /// Call after sending a message.
    func sent() { if sentOn { send(false) } }

    private func send(_ on: Bool) {
        guard let channel else { return }
        lastSent = on ? Date() : .distantPast
        sentOn = on
        Task { try? await channel.broadcast(event: "typing", message: TypingSignal(on: on)) }
    }

    private func received(_ on: Bool) {
        expiry?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { otherTyping = on }
        guard on else { return }
        expiry = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { otherTyping = false }
        }
    }
}

/// Three bouncing dots in a chat bubble.
struct TypingBubble: View {
    @State private var phase = false
    var body: some View {
        HStack {
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(Nova.secondary).frame(width: 7, height: 7)
                        .offset(y: phase ? -3 : 3)
                        .animation(.easeInOut(duration: 0.45).repeatForever().delay(Double(i) * 0.15), value: phase)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 13)
            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Spacer(minLength: 60)
        }
        .padding(.horizontal, 12)
        .onAppear { phase = true }
        .accessibilityElement()
        .accessibilityLabel("En train d'écrire")
    }
}
