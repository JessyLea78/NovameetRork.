import SwiftUI
import Supabase

// MARK: - Mission A1 : stories à la une publiques, co-auteurs acceptés, brouillons
// complets, mode invisible, profils masqués du fil — toutes tables existantes, RLS inchangées
// hors migration 36 (visibilité « Amis proches » des posts + lecture des co-auteurs acceptés).

nonisolated struct HighlightProfileRow: Codable, Identifiable, Hashable, Sendable {
    var id: UUID; var userId: UUID; var title: String; var coverUrl: String?
    enum CodingKeys: String, CodingKey { case id, userId = "user_id", title, coverUrl = "cover_url" }
}
nonisolated struct HighlightItemRow: Decodable, Sendable {
    var position: Int; var story: Story?
}
nonisolated struct CollabProfileRow: Decodable, Sendable {
    var postId: UUID; var userId: UUID; var profile: Profile?
    enum CodingKeys: String, CodingKey { case postId = "post_id", userId = "user_id", profile }
}
nonisolated struct CollabPostIdRow: Decodable, Sendable {
    var postId: UUID
    enum CodingKeys: String, CodingKey { case postId = "post_id" }
}
nonisolated struct InvisibleUpdate: Encodable, Sendable {
    let invisible: Bool
}

extension API {
    /// Stories à la une d'un profil consulté (RLS : lisible sauf blocage).
    static func highlights(of user: UUID) async throws -> [HighlightProfileRow] {
        try await db.from("story_highlights").select("id, user_id, title, cover_url")
            .eq("user_id", value: user.uuidString)
            .order("created_at", ascending: false).limit(30).execute().value
    }

    /// Stories d'un highlight, dans l'ordre choisi à la création (via highlight_items -> stories).
    static func highlightStories(_ highlight: UUID) async throws -> [Story] {
        let rows: [HighlightItemRow] = try await db.from("highlight_items")
            .select("position, story:stories(*, author:profiles!stories_user_id_fkey(*))")
            .eq("highlight_id", value: highlight.uuidString)
            .order("position", ascending: true).limit(50).execute().value
        return rows.compactMap(\.story)
    }

    /// Co-auteurs acceptés de plusieurs publications en une seule requête groupée
    /// (migration 36 : lisibles par quiconque peut voir la publication).
    static func collaboratorsByPost(_ ids: [UUID]) async throws -> [UUID: [Profile]] {
        guard !ids.isEmpty else { return [:] }
        let rows: [CollabProfileRow] = try await db.from("post_collaborators")
            .select("post_id, user_id, profile:profiles!post_collaborators_user_id_fkey(*)")
            .eq("status", value: "accepted")
            .in("post_id", values: ids.map(\.uuidString)).limit(200).execute().value
        var result: [UUID: [Profile]] = [:]
        for r in rows {
            guard let p = r.profile else { continue }
            result[r.postId, default: []].append(p)
        }
        return result
    }

    /// Publications où cet utilisateur est co-auteur accepté (affichées sur son profil).
    static func collabPostIds(for user: UUID, offset: Int = 0, limit: Int = 60) async throws -> [UUID] {
        guard limit > 0 else { return [] }
        let start = max(0, offset)
        let rows: [CollabPostIdRow] = try await db.from("post_collaborators").select("post_id")
            .eq("user_id", value: user.uuidString).eq("status", value: "accepted")
            .order("created_at", ascending: false).order("post_id", ascending: true)
            .range(from: start, to: start + limit - 1).execute().value
        return rows.map(\.postId)
    }

    static func posts(ids: [UUID]) async throws -> [Post] {
        guard !ids.isEmpty else { return [] }
        return try await db.from("posts").select(postSelect)
            .in("id", values: ids.map(\.uuidString))
            .order("created_at", ascending: false).limit(ids.count).execute().value
    }

    /// Brouillon complet depuis le composer (kind photo/video/text ; la story ne se brouillonne pas).
    static func saveDraftFull(caption: String, kind: String) async throws {
        try await db.from("post_drafts")
            .insert(DraftInsert(userId: try me(), kind: kind, caption: caption)).execute()
    }

    /// Mode invisible (`profiles.invisible`, déjà honoré par presence_ping / online_among côté serveur).
    static func setInvisible(_ on: Bool) async throws {
        try await db.from("profiles").update(InvisibleUpdate(invisible: on))
            .eq("id", value: try me().uuidString).execute()
    }

    /// Masque les publications d'un auteur dans mon fil (feed_preferences.hidden_profiles).
    static func hideInFeed(_ user: UUID) async throws {
        var prefs = try await feedPrefs()
        if !prefs.hiddenProfiles.contains(user) { prefs.hiddenProfiles.append(user) }
        try await saveFeedPrefs(prefs)
    }

    /// Filtre hashtags masqués + profils cachés (préférences du fil) appliqué aux listes déjà paginées.
    static func feedVisible(_ posts: [Post]) async -> [Post] {
        guard let prefs = try? await feedPrefs() else { return posts }
        let muted = Set(prefs.mutedHashtags.map { $0.lowercased() })
        let hidden = Set(prefs.hiddenProfiles)
        return posts.filter {
            !hidden.contains($0.userId)
                && Set($0.hashtags.map { $0.lowercased() }).isDisjoint(with: muted)
        }
    }
}

/// Rangée horizontale des stories à la une sur le profil consulté ; un appui ouvre le
/// lecteur existant sur les stories du highlight.
struct HighlightsRowView: View {
    let userId: UUID
    @State private var highlights: [HighlightProfileRow] = []
    @State private var viewer: StoryViewerContext?
    @State private var opening: UUID?

    var body: some View {
        Group {
            if !highlights.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(highlights) { h in
                            Button { open(h) } label: {
                                VStack(spacing: 6) {
                                    ZStack {
                                        Circle().fill(LinearGradient(colors: [Nova.cyan.opacity(0.35), Nova.violet.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                        if let url = h.coverUrl.flatMap(URL.init(string:)), h.coverUrl?.hasPrefix("http") == true {
                                            RemoteImage(url: url) { NovaMark(size: 34, animated: false).opacity(0.6) }
                                        } else {
                                            Text(String(h.title.prefix(1)).uppercased())
                                                .font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                                        }
                                        if opening == h.id { ProgressView().tint(.white) }
                                    }
                                    .frame(width: 68, height: 68)
                                    .clipShape(Circle())
                                    .overlay(Circle().strokeBorder(LinearGradient(colors: [Nova.cyan, Nova.violet], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2))
                                    Text(h.title).font(.caption.weight(.medium)).foregroundStyle(.white)
                                        .lineLimit(1).frame(width: 76)
                                }
                            }
                            .buttonStyle(PressableStyle())
                            .disabled(opening != nil)
                            .accessibilityLabel("Story à la une : \(h.title)")
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
        .task(id: userId) { highlights = (try? await API.highlights(of: userId)) ?? [] }
        .fullScreenCover(item: $viewer) { ctx in
            StoryViewer(groups: ctx.groups, startIndex: ctx.index) {}
        }
    }

    private func open(_ h: HighlightProfileRow) {
        opening = h.id
        Task {
            defer { opening = nil }
            guard let stories = try? await API.highlightStories(h.id), !stories.isEmpty,
                  let first = stories.first else { return }
            let group = StoryGroup(userId: first.userId, author: first.author, stories: stories)
            viewer = StoryViewerContext(groups: [group], index: 0)
        }
    }
}
