import SwiftUI
import Supabase

nonisolated struct ProfileNoteRow: Codable, Sendable { var userId: UUID; var body: String; var expiresAt: Date
    enum CodingKeys: String, CodingKey { case userId = "user_id", body, expiresAt = "expires_at" } }
nonisolated struct CloseFriendRow: Codable, Sendable { var ownerId: UUID; var friendId: UUID
    enum CodingKeys: String, CodingKey { case ownerId = "owner_id", friendId = "friend_id" } }
nonisolated struct DraftRow: Codable, Identifiable, Sendable { var id: UUID; var caption: String?; var kind: String; var updatedAt: Date
    enum CodingKeys: String, CodingKey { case id, caption, kind, updatedAt = "updated_at" } }
nonisolated struct DraftInsert: Codable, Sendable { var userId: UUID; var kind: String; var caption: String
    enum CodingKeys: String, CodingKey { case userId = "user_id", kind, caption } }
nonisolated struct FeedPrefRow: Codable, Sendable { var userId: UUID; var mode: String; var mutedHashtags: [String]; var hiddenProfiles: [UUID] = []
    enum CodingKeys: String, CodingKey { case userId = "user_id", mode, mutedHashtags = "muted_hashtags", hiddenProfiles = "hidden_profiles" } }
nonisolated struct RepostRow: Codable, Sendable { var userId: UUID; var postId: UUID
    enum CodingKeys: String, CodingKey { case userId = "user_id", postId = "post_id" } }

extension API {
    static func myNote() async throws -> ProfileNoteRow? {
        let rows: [ProfileNoteRow] = try await db.from("profile_notes").select("user_id, body, expires_at")
            .eq("user_id", value: try me().uuidString).gt("expires_at", value: Date().ISO8601Format()).limit(1).execute().value
        return rows.first
    }
    /// Note de 60 caractères max, visible 24 h par les amis.
    static func saveNote(_ text: String) async throws {
        let now = Date()
        try await db.from("profile_notes").upsert(ProfileNoteRow(userId: try me(), body: String(text.prefix(60)), expiresAt: now.addingTimeInterval(24 * 3600 - 60)),
                                                 onConflict: "user_id").execute()
    }
    static func deleteNote() async throws { try await db.from("profile_notes").delete().eq("user_id", value: try me().uuidString).execute() }

    static func closeFriendIds() async throws -> [UUID] {
        let rows: [CloseFriendRow] = try await db.from("close_friends").select("owner_id, friend_id").eq("owner_id", value: try me().uuidString).execute().value
        return rows.map(\.friendId)
    }
    static func closeFriends() async throws -> [Profile] {
        let ids = try await closeFriendIds()
        if ids.isEmpty { return [] }
        return try await db.from("profiles").select().in("id", values: ids.map(\.uuidString)).execute().value
    }
    static func addCloseFriend(_ id: UUID) async throws {
        try await db.from("close_friends").upsert(CloseFriendRow(ownerId: try me(), friendId: id), onConflict: "owner_id,friend_id").execute()
    }
    static func removeCloseFriend(_ id: UUID) async throws {
        try await db.from("close_friends").delete().eq("owner_id", value: try me().uuidString).eq("friend_id", value: id.uuidString).execute()
    }

    static func drafts() async throws -> [DraftRow] {
        try await db.from("post_drafts").select("id, caption, kind, updated_at").eq("user_id", value: try me().uuidString)
            .order("updated_at", ascending: false).limit(50).execute().value
    }
    static func saveDraft(_ caption: String) async throws {
        try await db.from("post_drafts").insert(DraftInsert(userId: try me(), kind: "text", caption: caption)).execute()
    }
    static func deleteDraft(_ id: UUID) async throws { try await db.from("post_drafts").delete().eq("id", value: id.uuidString).execute() }

    static func feedPrefs() async throws -> FeedPrefRow {
        let uid = try me()
        let rows: [FeedPrefRow] = try await db.from("feed_preferences").select("user_id, mode, muted_hashtags, hidden_profiles").eq("user_id", value: uid.uuidString).limit(1).execute().value
        return rows.first ?? FeedPrefRow(userId: uid, mode: "for_you", mutedHashtags: [])
    }
    static func saveFeedPrefs(_ p: FeedPrefRow) async throws {
        try await db.from("feed_preferences").upsert(p, onConflict: "user_id").execute()
    }

    static func repost(_ post: UUID) async throws {
        try await db.from("reposts").upsert(RepostRow(userId: try me(), postId: post), onConflict: "user_id,post_id").execute()
    }
    static func unrepost(_ post: UUID) async throws {
        try await db.from("reposts").delete().eq("user_id", value: try me().uuidString).eq("post_id", value: post.uuidString).execute()
    }
}

/// Espace social : note de profil, amis proches, brouillons et préférences du fil (tout est enregistré dans Supabase, protégé par RLS).
struct SocialSpaceView: View {
    @Environment(ToastCenter.self) private var toast
    @State private var note = ""
    @State private var hasNote = false
    @State private var close: [Profile] = []
    @State private var pickCloseFriend = false
    @State private var drafts: [DraftRow] = []
    @State private var newDraft = ""
    @State private var prefs: FeedPrefRow?
    @State private var hiddenList: [Profile] = []
    @State private var muted = ""
    @State private var busy = false

    var body: some View {
        List {
            Section {
                TextField("Votre note (60 caractères)", text: $note).onChange(of: note) { _, v in if v.count > 60 { note = String(v.prefix(60)) } }
                HStack {
                    Button("Publier la note") { run { try await API.saveNote(note); hasNote = true; toast.show("Note publiée pour 24 h") } }
                        .disabled(note.trimmingCharacters(in: .whitespaces).isEmpty)
                    Spacer()
                    if hasNote { Button("Supprimer", role: .destructive) { run { try await API.deleteNote(); note = ""; hasNote = false } } }
                }
            } header: { Text("Note de profil") } footer: { Text("Visible 24 h par vos amis.") }

            Section {
                ForEach(close) { p in
                    HStack { Avatar(url: p.avatarURL, name: p.name, size: 34); Text(p.name); Spacer() }
                        .swipeActions { Button("Retirer", role: .destructive) { run { try await API.removeCloseFriend(p.id); close.removeAll { $0.id == p.id } } } }
                }
                Button("Ajouter un ami proche", systemImage: "star.circle.fill") { pickCloseFriend = true }
            } header: { Text("Amis proches") } footer: { Text("Seuls vos amis peuvent être ajoutés. Cette liste est privée.") }

            HighlightsSection()
            CollabInvitesSection()

            Section {
                ForEach(drafts) { d in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.caption ?? "Sans texte").lineLimit(2)
                        Text(d.updatedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Nova.secondary)
                    }
                    .swipeActions { Button("Supprimer", role: .destructive) { run { try await API.deleteDraft(d.id); drafts.removeAll { $0.id == d.id } } } }
                }
                TextField("Nouveau brouillon", text: $newDraft, axis: .vertical)
                Button("Enregistrer le brouillon") { run { try await API.saveDraft(newDraft); newDraft = ""; drafts = try await API.drafts() } }
                    .disabled(newDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: { Text("Brouillons") }

            if let prefs {
                Section {
                    Picker("Fil d'actualité", selection: Binding(get: { prefs.mode }, set: { m in var p = prefs; p.mode = m; self.prefs = p; run { try await API.saveFeedPrefs(p) } })) {
                        Text("Pour vous").tag("for_you"); Text("Abonnements").tag("following"); Text("Récent").tag("recent")
                    }
                    ForEach(prefs.mutedHashtags, id: \.self) { h in
                        Text("#\(h)").swipeActions { Button("Réactiver", role: .destructive) { var p = prefs; p.mutedHashtags.removeAll { $0 == h }; self.prefs = p; run { try await API.saveFeedPrefs(p) } } }
                    }
                    HStack {
                        TextField("Masquer un hashtag", text: $muted).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Ajouter") {
                            let h = muted.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
                            guard !h.isEmpty else { return }
                            var p = prefs; if !p.mutedHashtags.contains(h) { p.mutedHashtags.append(h) }
                            self.prefs = p; muted = ""; run { try await API.saveFeedPrefs(p) }
                        }
                    }
                } header: { Text("Personnalisation du fil") }
                Section {
                    if hiddenList.isEmpty {
                        Text("Aucun profil masqué").foregroundStyle(Nova.secondary)
                    }
                    ForEach(hiddenList) { p in
                        HStack { Avatar(url: p.avatarURL, name: p.name, size: 34); VStack(alignment: .leading) { Text(p.name); Text("@\(p.username)").font(.caption).foregroundStyle(Nova.secondary) }; Spacer() }
                            .swipeActions { Button("Réafficher") { unhide(p.id) } }
                    }
                    ForEach(prefs.hiddenProfiles.filter { id in !hiddenList.contains { $0.id == id } }, id: \.self) { id in
                        HStack { Text(id.uuidString.prefix(8) + "…").foregroundStyle(Nova.secondary); Spacer(); Button("Réafficher") { unhide(id) } }
                    }
                } header: { Text("Profils masqués du fil") } footer: { Text("Leurs publications n'apparaissent plus dans votre fil. Réaffichez-les quand vous voulez.") }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Nova.bg.ignoresSafeArea())
        .navigationTitle("Espace social")
        .task { await load() }
        .sheet(isPresented: $pickCloseFriend) {
            FriendPickerSheet(title: "Amis proches", actionTitle: "Ajouter") { friend in
                try await API.addCloseFriend(friend.id)
                close = (try? await API.closeFriends()) ?? close
                return "\(friend.name) ajouté(e)"
            }
        }
    }

    private func load() async {
        if let n = try? await API.myNote() { note = n.body; hasNote = true }
        close = (try? await API.closeFriends()) ?? []
        drafts = (try? await API.drafts()) ?? []
        prefs = try? await API.feedPrefs()
        await loadHidden()
    }

    private func loadHidden() async {
        guard let ids = prefs?.hiddenProfiles, !ids.isEmpty else { hiddenList = []; return }
        hiddenList = (try? await Supa.client.from("profiles").select(API.profileSelect).in("id", values: ids.map(\.uuidString)).execute().value) ?? []
    }

    private func unhide(_ id: UUID) {
        guard var p = prefs else { return }
        p.hiddenProfiles.removeAll { $0 == id }; prefs = p
        hiddenList.removeAll { $0.id == id }
        run { try await API.saveFeedPrefs(p); await loadHidden() }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        Task { do { try await work(); Haptics.soft() } catch { toast.show(friendlyMessage(error), error: true) } }
    }
}
