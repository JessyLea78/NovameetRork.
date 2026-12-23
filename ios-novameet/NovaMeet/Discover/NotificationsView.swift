import SwiftUI
import Supabase

struct NotificationsView: View {
    @Environment(AppSession.self) private var session
    @Environment(Router.self) private var router
    @Environment(BadgeCenter.self) private var badges
    @Environment(ToastCenter.self) private var toast
    @State private var items: [AppNotification] = []
    @State private var prefs: PrivateProfile?
    @State private var loading = true
    @State private var error: String?

    private var visible: [AppNotification] {
        guard let prefs else { return items }
        return items.filter { n in
            switch n.kind {
            case "like": prefs.notifyLikes
            case "comment", "story_comment": prefs.notifyComments
            case "follow": prefs.notifyFollows
            case "message": prefs.notifyMessages
            case "mention": prefs.notifyMentions ?? true
            case "live", "live_cohost", "live_invite": prefs.notifyLive ?? true
            case "channel_post": prefs.notifyChannels ?? true
            default: true
            }
        }
    }

    var body: some View {
        List {
            if let error { ErrorBanner(message: error).listRowBackground(Color.clear) }
            ForEach(visible) { n in
                Button { Task { await open(n) } } label: { row(n) }
                    .buttonStyle(.plain)
                .listRowBackground(n.read ? Color.clear : Nova.blue.opacity(0.08))
                .listRowSeparatorTint(.white.opacity(0.08))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.5))
        .overlay {
            if loading { ProgressView().tint(Nova.secondary) }
            else if visible.isEmpty && error == nil {
                EmptyState(icon: "bell.slash", title: "Aucune notification", message: "Les j'aime, commentaires, abonnements, messages, appels manqués et invitations NovaGames apparaîtront ici.")
            }
        }
        .refreshable { await load() }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Tout lire") { markAll() }
                    .disabled(!items.contains { !$0.read })
            }
        }
        .task { await load() }
        .task { await listen() }
    }

    /// Tap sur une notification : marque celle-ci lue (cette ligne seulement), puis ouvre
    /// la destination EXACTE de son type. Aucun repli générique : contenu sans identifiant
    /// exploitable (ni repli legacy retrouvable) → .unavailable (« Ce contenu n'est plus
    /// disponible »), jamais le profil de l'acteur ou un hub sans rapport.
    private func open(_ n: AppNotification) async {
        if !n.read, let idx = items.firstIndex(where: { $0.id == n.id }) {
            items[idx].read = true
            _ = try? await API.markNotificationRead(id: n.id)
            if let uid = session.userId { await badges.refresh(userId: uid) }
        }
        let route = await destination(for: n)
        switch route {
        case .chat(let conv, let other):
            router.tab = .messages
            router.popToRoot(.messages)
            router.messages.append(.chat(conv, other))
        case .onlineMatch, .room:
            router.openGame(route)
        case .live:
            router.tab = .live
            router.popToRoot(.live)
        default:
            router.push(route)
        }
    }

    /// Mapping strict type → destination. Les ids sont ceux de la ligne `notifications`
    /// (post_id / conversation_id / channel_id, plus match_id / room_id / live_id depuis la
    /// migration 41) — jamais actor_id à la place d'un identifiant de contenu.
    private func destination(for n: AppNotification) async -> Route {
        switch n.kind {
        case "message", "call":
            // Privé ou groupe : même écran, conversation exacte. Appel manqué inclus.
            if let conv = n.conversationId { return .chat(conv, n.actor) }
            return .unavailable
        case "follow":
            if let actor = n.actor { return .profile(actor.id) }
            return .unavailable
        case "story_comment":
            if let storyId = n.storyId { return .storyComments(storyId) }
            return .unavailable
        case "like", "comment", "mention", "story", "collab_invite", "collab_response":
            if let postId = n.postId { return .sharedPost(postId) }
            return .unavailable
        case "channel_post":
            if let channelId = n.channelId { return .channel(channelId) }
            return .unavailable
        case "live_invite":
            return .live
        case "live":
            if let liveId = n.liveId { return .liveRoom(liveId) }
            // Ancienne ligne sans live_id : le live EN COURS de cet hôte, sinon indisponible.
            if let actor = n.actor, let liveId = await currentLiveId(hostId: actor.id) { return .liveRoom(liveId) }
            return .unavailable
        case "live_cohost":
            if let liveId = n.liveId { return .liveRoom(liveId) }
            if let liveId = await invitedCohostLiveId() { return .liveRoom(liveId) }
            return .unavailable
        case "live_invite":
            // Ouvrir le hub uniquement; l'invitation ne rejoint le LIVE qu'après Acceptation.
            return .live
        case "invite", "match":
            if let matchId = n.matchId { return .onlineMatch(matchId) }
            if let roomId = n.roomId { return .room(roomId) }
            // Ancienne ligne sans id : invitation encore en attente de cet acteur.
            if let actor = n.actor {
                if let matchId = await pendingMatchId(hostId: actor.id) { return .onlineMatch(matchId) }
                if let roomId = await pendingRoomId(hostId: actor.id) { return .room(roomId) }
            }
            return .unavailable
        case "founder_invitation":
            return .myFounderInvitations
        case "founder_accepted", "founder_refused":
            return .ownerFounderInvitations
        case "founder_welcome":
            return .founderSpace
        case "world":
            return .novaWorld
        default:
            // Type futur/inconnu : seuls les identifiants de contenu présents font foi.
            if let conv = n.conversationId { return .chat(conv, n.actor) }
            if let channelId = n.channelId { return .channel(channelId) }
            if let postId = n.postId { return .sharedPost(postId) }
            if let liveId = n.liveId { return .liveRoom(liveId) }
            if let matchId = n.matchId { return .onlineMatch(matchId) }
            if let roomId = n.roomId { return .room(roomId) }
            return .unavailable
        }
    }

    /// Repli legacy « live » : live en cours de l'hôte (les anciennes lignes n'ont pas de live_id).
    private func currentLiveId(hostId: UUID) async -> UUID? {
        let rows: [IDRow] = (try? await Supa.client.from("lives").select("id")
            .eq("host_id", value: hostId.uuidString).eq("status", value: "live")
            .order("started_at", ascending: false).limit(1).execute().value) ?? []
        return rows.first?.id
    }

    /// Repli legacy « live_cohost » : mon invitation co-animateur encore en attente.
    private func invitedCohostLiveId() async -> UUID? {
        guard let me = session.userId else { return nil }
        let rows: [LiveIdRow] = (try? await Supa.client.from("live_participants").select("live_id")
            .eq("user_id", value: me.uuidString).eq("role", value: "cohost").eq("status", value: "invited")
            .limit(1).execute().value) ?? []
        return rows.first?.liveId
    }

    /// Repli legacy « invite » : match 1v1 encore en attente où je suis l'invité.
    private func pendingMatchId(hostId: UUID) async -> UUID? {
        guard let me = session.userId else { return nil }
        let rows: [IDRow] = (try? await Supa.client.from("game_matches").select("id")
            .eq("guest_id", value: me.uuidString).eq("host_id", value: hostId.uuidString).eq("status", value: "invited")
            .order("created_at", ascending: false).limit(1).execute().value) ?? []
        return rows.first?.id
    }

    /// Repli legacy « invite » : salon encore en lobby où je suis invité, hôte = l'acteur.
    private func pendingRoomId(hostId: UUID) async -> UUID? {
        guard let me = session.userId else { return nil }
        let rows: [RoomPlayerRow] = (try? await Supa.client.from("game_room_players").select("room_id")
            .eq("user_id", value: me.uuidString).eq("status", value: "invited")
            .order("joined_at", ascending: false).limit(5).execute().value) ?? []
        for row in rows {
            let rooms: [IDRow] = (try? await Supa.client.from("game_rooms").select("id")
                .eq("id", value: row.roomId.uuidString).eq("host_id", value: hostId.uuidString).eq("status", value: "lobby")
                .limit(1).execute().value) ?? []
            if let room = rooms.first { return room.id }
        }
        return nil
    }

    private func row(_ n: AppNotification) -> some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                Avatar(url: n.actor?.avatarURL, name: n.actor?.name ?? "N", size: 48)
                Image(systemName: icon(n.kind))
                    .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(color(n.kind), in: Circle())
                    .overlay(Circle().strokeBorder(Nova.bg, lineWidth: 2))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(text(n)).font(.subheadline).foregroundStyle(.white).lineLimit(3)
                Text(relativeTime(n.createdAt)).font(.caption).foregroundStyle(Nova.secondary)
            }
            Spacer()
            if !n.read { Circle().fill(Nova.gradient).frame(width: 8, height: 8) }
        }
        .padding(.vertical, 4)
    }

    private func text(_ n: AppNotification) -> AttributedString {
        var name = AttributedString(n.actor?.name ?? "NovaMeet")
        name.font = .subheadline.bold()
        if n.kind == "call" {
            let label = n.body.isEmpty ? "Appel manqué" : n.body
            return AttributedString(label + " de ") + name
        }
        let rest: String
        if n.kind == "founder_invitation" {
            rest = " vous a envoyé une invitation fondateur. Ouvrez votre enveloppe pour répondre."
        } else if n.kind == "founder_accepted" {
            rest = " a accepté votre invitation fondateur."
        } else if n.kind == "founder_refused" {
            rest = " a refusé votre invitation fondateur."
        } else if n.kind == "collab_invite" {
            rest = " vous invite à collaborer sur une publication"
        } else if n.kind == "collab_response" {
            rest = n.body == "collaboration_refusee" ? " a refusé votre invitation à collaborer" : " a accepté votre invitation à collaborer"
        } else if n.kind == "channel_post" {
            rest = n.body.isEmpty ? " a publié dans une de vos chaînes" : " a publié dans une chaîne : " + n.body
        } else if !n.body.isEmpty {
            rest = " " + n.body
        } else {
            switch n.kind {
            case "like": rest = " a aimé votre publication"
            case "comment": rest = " a commenté votre publication"
            case "follow": rest = " a commencé à vous suivre"
            case "mention": rest = " vous a mentionné"
            case "message": rest = " vous a envoyé un message"
            case "story": rest = " a réagi à votre story"
            case "live": rest = " est en LIVE"
            case "live_cohost": rest = " vous invite comme co-animateur"
            default: rest = ""
            }
        }
        return name + AttributedString(rest)
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "like": "heart.fill"
        case "comment", "story_comment": "bubble.right.fill"
        case "follow": "person.fill.badge.plus"
        case "mention": "at"
        case "message": "envelope.fill"
        case "story": "sparkles"
        case "call": "phone.fill"
        case "invite": "gamecontroller.fill"
        case "founder_welcome": "crown.fill"
        case "founder_invitation": "envelope.badge.fill"
        case "founder_accepted": "checkmark.seal.fill"
        case "founder_refused": "envelope.badge"
        case "live": "dot.radiowaves.left.and.right"
        case "live_cohost", "live_invite": "person.2.fill"
        case "collab_invite", "collab_response": "person.2.fill"
        case "channel_post": "number"
        default: "bell.fill"
        }
    }

    private func color(_ kind: String) -> Color {
        switch kind {
        case "like": Nova.pink
        case "comment", "story_comment", "mention": Nova.blue
        case "follow": Nova.violet
        case "call": Nova.danger
        case "invite": Nova.violet
        case "founder_welcome", "founder_invitation", "founder_accepted", "founder_refused": Nova.founderGold
        case "live", "live_cohost", "live_invite": Nova.danger
        case "collab_invite", "collab_response": Nova.violet
        case "channel_post": Nova.cyan
        default: Nova.cyan
        }
    }

    private func load() async {
        error = nil
        do {
            async let n = API.notifications()
            async let p = API.privateProfile()
            items = try await n
            prefs = try? await p
        } catch { self.error = friendlyMessage(error) }
        loading = false
        // Lot 2 : ouvrir la liste acquitte le badge. On n'acquitte que les notifications
        // visibles (préférences respectées) et on ne modifie pas `items` : les lignes
        // gardent leur surlignage jusqu'au prochain chargement, rien ne « saute » à l'écran.
        let unreadVisible = visible.filter { !$0.read }.map(\.id)
        if !unreadVisible.isEmpty {
            try? await API.markNotificationsRead(ids: unreadVisible)
            if let uid = session.userId { await badges.refresh(userId: uid) }
        }
    }

    private func markAll() {
        Task {
            do {
                try await API.markAllNotificationsRead()
                await load()
                if let uid = session.userId { await badges.refresh(userId: uid) }
            } catch { toast.error(error) }
        }
    }

    private func listen() async {
        guard let uid = session.userId else { return }
        let channel = Supa.base.channel("notif-list-\(UUID().uuidString.prefix(8))")
        let inserts = channel.postgresChange(InsertAction.self, schema: "public", table: "notifications", filter: "user_id=eq.\(uid.uuidString.lowercased())")
        do { try await channel.subscribeWithError() } catch { return }
        for await _ in inserts { await load() }
        await channel.unsubscribe()
    }
}

nonisolated struct LiveIdRow: Codable, Sendable {
    let liveId: UUID
    enum CodingKeys: String, CodingKey { case liveId = "live_id" }
}

nonisolated struct RoomPlayerRow: Codable, Sendable {
    let roomId: UUID
    enum CodingKeys: String, CodingKey { case roomId = "room_id" }
}

/// Notification de publication en chaîne : charge la chaîne (membre, donc lisible en RLS)
/// puis ouvre son écran de détail. Route.channel (Navigation.swift) — utilisé aussi par
/// les deep links push.
struct ChannelNotificationDestination: View {
    let channelId: UUID
    @State private var channel: ChannelRow?
    @State private var loading = true

    var body: some View {
        Group {
            if let channel {
                ChannelDetailView(channel: channel)
            } else if loading {
                ProgressView().tint(Nova.cyan)
            } else {
                EmptyState(icon: "number", title: "Chaîne indisponible", message: "Ce contenu n'est plus disponible : cette chaîne a été supprimée ou vous n'en êtes plus membre.")
            }
        }
        .task {
            let rows: [ChannelRow] = (try? await Supa.client.from("channels")
                .select("id, owner_id, title, description")
                .eq("id", value: channelId.uuidString).limit(1).execute().value) ?? []
            channel = rows.first
            loading = false
        }
    }
}
