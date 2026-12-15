import SwiftUI
import Supabase

nonisolated struct ChannelRow: Codable, Identifiable, Hashable, Sendable {
    var id: UUID; var ownerId: UUID; var title: String; var description: String?
    enum CodingKeys: String, CodingKey { case id, ownerId = "owner_id", title, description }
}
nonisolated struct ChannelInsert: Codable, Sendable {
    var id: UUID; var ownerId: UUID; var title: String; var description: String
    enum CodingKeys: String, CodingKey { case id, ownerId = "owner_id", title, description }
}
nonisolated struct ChannelMemberInsert: Codable, Sendable {
    var channelId: UUID; var userId: UUID; var role: String
    enum CodingKeys: String, CodingKey { case channelId = "channel_id", userId = "user_id", role }
}
nonisolated struct ChannelPostRow: Codable, Identifiable, Sendable {
    var id: UUID; var body: String?; var createdAt: Date
    enum CodingKeys: String, CodingKey { case id, body, createdAt = "created_at" }
}
nonisolated struct ChannelPostInsert: Codable, Sendable {
    var channelId: UUID; var authorId: UUID; var body: String
    enum CodingKeys: String, CodingKey { case channelId = "channel_id", authorId = "author_id", body }
}
nonisolated struct TagsRow: Codable, Sendable { var hashtags: [String]? }

extension API {
    static func myChannels() async throws -> [ChannelRow] {
        try await db.from("channels").select("id, owner_id, title, description").order("created_at", ascending: false).limit(50).execute().value
    }
    static func createChannel(title: String, description: String) async throws {
        let uid = try me(); let id = UUID()
        try await db.from("channels").insert(ChannelInsert(id: id, ownerId: uid, title: title, description: description)).execute()
        try await db.from("channel_members").upsert(ChannelMemberInsert(channelId: id, userId: uid, role: "owner"), onConflict: "channel_id,user_id").execute()
    }
    static func addChannelMember(_ channel: UUID, _ user: UUID) async throws {
        try await db.from("channel_members").upsert(ChannelMemberInsert(channelId: channel, userId: user, role: "member"), onConflict: "channel_id,user_id").execute()
    }
    static func channelPosts(_ channel: UUID, before: Date? = nil) async throws -> [ChannelPostRow] {
        var q = db.from("channel_posts").select("id, body, created_at").eq("channel_id", value: channel.uuidString)
        if let before { q = q.lt("created_at", value: before.ISO8601Format()) }
        return try await q.order("created_at", ascending: false).limit(30).execute().value
    }
    static func postToChannel(_ channel: UUID, _ body: String) async throws {
        try await db.from("channel_posts").insert(ChannelPostInsert(channelId: channel, authorId: try me(), body: body)).execute()
    }
    /// Nova Trends : hashtags les plus utilisés ces 3 derniers jours (publications publiques déjà publiées).
    static func trends() async throws -> [(tag: String, count: Int)] {
        let since = Date().addingTimeInterval(-3 * 86400).ISO8601Format()
        let rows: [TagsRow] = try await db.from("posts").select("hashtags").eq("visibility", value: "public")
            .gte("created_at", value: since).lte("publish_at", value: Date().ISO8601Format()).limit(600).execute().value
        var c: [String: Int] = [:]
        for r in rows { for t in Set((r.hashtags ?? []).map { $0.lowercased() }) where !t.isEmpty { c[t, default: 0] += 1 } }
        return c.sorted { $0.value > $1.value }.prefix(20).map { ($0.key, $0.value) }
    }
}

struct ChannelsView: View {
    @Environment(ToastCenter.self) private var toast
    @State private var channels: [ChannelRow] = []
    @State private var title = ""
    @State private var desc = ""
    @State private var loading = true

    var body: some View {
        List {
            Section("Nouvelle chaîne") {
                TextField("Nom de la chaîne", text: $title)
                TextField("Description", text: $desc)
                Button("Créer") {
                    Task {
                        do { try await API.createChannel(title: title.trimmingCharacters(in: .whitespaces), description: desc); title = ""; desc = ""; Haptics.success(); channels = try await API.myChannels() }
                        catch { toast.show(friendlyMessage(error), error: true) }
                    }
                }.disabled(title.trimmingCharacters(in: .whitespaces).count < 2)
            }
            Section("Mes chaînes") {
                if loading { ProgressView().tint(Nova.cyan) }
                else if channels.isEmpty { Text("Aucune chaîne pour l'instant.").foregroundStyle(Nova.secondary) }
                ForEach(channels) { c in
                    NavigationLink { ChannelDetailView(channel: c) } label: {
                        VStack(alignment: .leading) { Text(c.title).font(.headline); if let d = c.description, !d.isEmpty { Text(d).font(.caption).foregroundStyle(Nova.secondary) } }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden).background(Nova.bg.ignoresSafeArea())
        .navigationTitle("Chaînes")
        .task { channels = (try? await API.myChannels()) ?? []; loading = false }
    }
}

struct ChannelDetailView: View {
    let channel: ChannelRow
    @Environment(ToastCenter.self) private var toast
    @Environment(AppSession.self) private var session
    @State private var posts: [ChannelPostRow] = []
    @State private var text = ""
    @State private var invite = false
    @State private var more = true
    private var isOwner: Bool { channel.ownerId == session.userId }

    var body: some View {
        List {
            if isOwner {
                Section {
                    TextField("Message pour la chaîne", text: $text, axis: .vertical)
                    Button("Publier") {
                        Task { do { try await API.postToChannel(channel.id, text); text = ""; Haptics.soft(); posts = try await API.channelPosts(channel.id) } catch { toast.show(friendlyMessage(error), error: true) } }
                    }.disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Inviter un ami", systemImage: "person.badge.plus") { invite = true }
                }
            }
            Section {
                ForEach(posts) { p in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(p.body ?? "")
                        Text(p.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Nova.secondary)
                    }
                    .onAppear { if p.id == posts.last?.id && more { Task { await loadMore() } } }
                }
            }
        }
        .scrollContentBackground(.hidden).background(Nova.bg.ignoresSafeArea())
        .navigationTitle(channel.title)
        .task { posts = (try? await API.channelPosts(channel.id)) ?? [] }
        .sheet(isPresented: $invite) {
            FriendPickerSheet(title: "Inviter", actionTitle: "Inviter") { f in
                try await API.addChannelMember(channel.id, f.id); return "\(f.name) a rejoint la chaîne"
            }
        }
    }
    private func loadMore() async {
        guard let last = posts.last?.createdAt else { return }
        let next = (try? await API.channelPosts(channel.id, before: last)) ?? []
        if next.isEmpty { more = false } else { posts += next }
    }
}

struct TrendsView: View {
    @State private var items: [(tag: String, count: Int)] = []
    @State private var loading = true
    var body: some View {
        List {
            if loading { ProgressView().tint(Nova.cyan) }
            else if items.isEmpty { Text("Pas encore de tendance.").foregroundStyle(Nova.secondary) }
            ForEach(Array(items.enumerated()), id: \.offset) { i, t in
                NavigationLink(value: Route.hashtag(t.tag)) {
                    HStack { Text("\(i + 1)").font(.headline).foregroundStyle(Nova.cyan).frame(width: 28)
                        Text("#\(t.tag)").font(.headline); Spacer(); Text("\(t.count)").foregroundStyle(Nova.secondary) }
                }
            }
        }
        .scrollContentBackground(.hidden).background(Nova.bg.ignoresSafeArea())
        .navigationTitle("Nova Trends")
        .task { items = (try? await API.trends()) ?? []; loading = false }
    }
}
