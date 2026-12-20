import SwiftUI
import Supabase

nonisolated struct HighlightRow: Codable, Identifiable, Hashable, Sendable {
    var id: UUID; var title: String
}
nonisolated struct HighlightInsert: Codable, Sendable {
    var id: UUID; var userId: UUID; var title: String; var coverUrl: String?
    enum CodingKeys: String, CodingKey { case id, userId = "user_id", title, coverUrl = "cover_url" }
}
nonisolated struct HighlightItemInsert: Codable, Sendable {
    var highlightId: UUID; var storyId: UUID; var position: Int
    enum CodingKeys: String, CodingKey { case highlightId = "highlight_id", storyId = "story_id", position }
}
nonisolated struct MyStoryRow: Codable, Identifiable, Sendable {
    var id: UUID; var mediaUrl: String?; var createdAt: Date
    enum CodingKeys: String, CodingKey { case id, mediaUrl = "media_url", createdAt = "created_at" }
}
nonisolated struct CollabInvite: Codable, Identifiable, Sendable {
    var postId: UUID; var status: String
    var id: UUID { postId }
    enum CodingKeys: String, CodingKey { case postId = "post_id", status }
}
nonisolated struct CollabInsert: Codable, Sendable {
    var postId: UUID; var userId: UUID; var invitedBy: UUID; var status: String
    enum CodingKeys: String, CodingKey { case postId = "post_id", userId = "user_id", invitedBy = "invited_by", status }
}
nonisolated struct CollabStatus: Codable, Sendable { var status: String }

extension API {
    static func myHighlights() async throws -> [HighlightRow] {
        try await db.from("story_highlights").select("id, title").eq("user_id", value: try me().uuidString)
            .order("created_at", ascending: false).limit(30).execute().value
    }
    static func myActiveStories() async throws -> [MyStoryRow] {
        try await db.from("stories").select("id, media_url, created_at").eq("user_id", value: try me().uuidString)
            .gt("expires_at", value: Date().ISO8601Format()).order("created_at", ascending: false).limit(30).execute().value
    }
    static func createHighlight(title: String, stories: [MyStoryRow]) async throws {
        let id = UUID()
        try await db.from("story_highlights").insert(HighlightInsert(id: id, userId: try me(), title: title, coverUrl: stories.first?.mediaUrl)).execute()
        let items = stories.enumerated().map { HighlightItemInsert(highlightId: id, storyId: $1.id, position: $0) }
        try await db.from("highlight_items").insert(items).execute()
    }
    static func deleteHighlight(_ id: UUID) async throws { try await db.from("story_highlights").delete().eq("id", value: id.uuidString).execute() }

    static func inviteCollaborator(post: UUID, user: UUID) async throws {
        try await db.from("post_collaborators").insert(CollabInsert(postId: post, userId: user, invitedBy: try me(), status: "pending")).execute()
    }
    static func collabInvites() async throws -> [CollabInvite] {
        try await db.from("post_collaborators").select("post_id, status").eq("user_id", value: try me().uuidString).eq("status", value: "pending").limit(30).execute().value
    }
    static func answerCollab(post: UUID, accept: Bool) async throws {
        try await db.from("post_collaborators").update(CollabStatus(status: accept ? "accepted" : "declined"))
            .eq("post_id", value: post.uuidString).eq("user_id", value: try me().uuidString).execute()
    }
}

/// Stories à la une : on choisit parmi ses stories encore actives ; l'ensemble est conservé après leur expiration.
struct HighlightsSection: View {
    @Environment(ToastCenter.self) private var toast
    @State private var items: [HighlightRow] = []
    @State private var stories: [MyStoryRow] = []
    @State private var picked = Set<UUID>()
    @State private var title = ""
    @State private var creating = false

    var body: some View {
        Section {
            ForEach(items) { h in
                Label(h.title, systemImage: "circle.hexagongrid.fill")
                    .swipeActions { Button("Supprimer", role: .destructive) { Task { try? await API.deleteHighlight(h.id); items.removeAll { $0.id == h.id } } } }
            }
            Button("Créer une story à la une", systemImage: "plus.circle.fill") { creating = true }
        } header: { Text("Stories à la une") }
        .task { items = (try? await API.myHighlights()) ?? [] }
        .sheet(isPresented: $creating) {
            NavigationStack {
                List {
                    TextField("Titre", text: $title)
                    Section("Choisir parmi vos stories actives") {
                        if stories.isEmpty { Text("Aucune story active.").foregroundStyle(Nova.secondary) }
                        ForEach(stories) { s in
                            Button { if picked.contains(s.id) { picked.remove(s.id) } else { picked.insert(s.id) } } label: {
                                HStack { Text(s.createdAt.formatted(date: .abbreviated, time: .shortened)); Spacer()
                                    if picked.contains(s.id) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Nova.cyan) } }
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden).background(Nova.bg.ignoresSafeArea())
                .navigationTitle("Nouvelle à la une")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Annuler") { creating = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Créer") {
                            Task {
                                do { try await API.createHighlight(title: title.trimmingCharacters(in: .whitespaces), stories: stories.filter { picked.contains($0.id) })
                                    items = try await API.myHighlights(); title = ""; picked = []; creating = false; Haptics.success()
                                } catch { toast.show(friendlyMessage(error), error: true) }
                            }
                        }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || picked.isEmpty)
                    }
                }
                .task { stories = (try? await API.myActiveStories()) ?? [] }
            }
        }
    }
}

/// Invitations à collaborer sur une publication, à accepter ou refuser.
struct CollabInvitesSection: View {
    @State private var invites: [CollabInvite] = []
    var body: some View {
        // Pas de `Section` ici : cette vue est insérée comme une simple ligne, et une
        // `Section` n'a de sens qu'au premier niveau d'une `List`/`Form`.
        VStack(alignment: .leading, spacing: 8) {
            if !invites.isEmpty {
                Text("Invitations de collaboration")
                    .font(.headline)
                    .foregroundStyle(Nova.secondary)
                ForEach(invites, id: \.id) { i in
                    row(i)
                }
            }
        }
        .task { invites = (try? await API.collabInvites()) ?? [] }
    }
    /// Ligne extraite : la même expression en ligne poussait l'inférence de type au-delà
    /// de ce que le compilateur accepte (« result builder » signalé sur la ligne du ForEach).
    @ViewBuilder
    private func row(_ i: CollabInvite) -> some View {
        HStack {
            Text("Publication collaborative")
            Spacer()
            Button("Accepter") { answer(i, true) }.buttonStyle(.borderedProminent).tint(Nova.cyan)
            Button("Refuser") { answer(i, false) }.buttonStyle(.bordered)
        }
    }

    private func answer(_ i: CollabInvite, _ accept: Bool) {
        Task { try? await API.answerCollab(post: i.postId, accept: accept); invites.removeAll { $0.postId == i.postId }; Haptics.soft() }
    }
}
