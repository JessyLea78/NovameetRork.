import SwiftUI
import Supabase

struct ConversationsView: View {
    @Environment(AppSession.self) private var session
    @Environment(BadgeCenter.self) private var badges
    @State private var conversations: [Conversation] = []
    @State private var loading = true
    @State private var error: String?
    @State private var query = ""
    @State private var showGroupCreate = false
    @Environment(Router.self) private var router

    private var filtered: [Conversation] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return conversations }
        return conversations.filter { c in
            if (c.title?.lowercased().contains(q) ?? false) { return true }
            let other = otherMember(c)?.profiles
            if (other?.username.lowercased().contains(q) ?? false) || (other?.name.lowercased().contains(q) ?? false) { return true }
            return c.conversationMembers.contains { $0.profiles?.username.lowercased().contains(q) ?? false || ($0.profiles?.name.lowercased().contains(q) ?? false) }
        }
    }

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.7)
            Group {
                if loading && conversations.isEmpty {
                    ProgressView().tint(Nova.secondary)
                } else if let error, conversations.isEmpty {
                    VStack(spacing: 12) {
                        ErrorBanner(message: error)
                        Button("Réessayer") { Task { await load() } }.foregroundStyle(Nova.cyan)
                    }.padding(20)
                } else if conversations.isEmpty {
                    VStack(spacing: 16) {
                        EmptyState(icon: "bubble.left.and.bubble.right", title: "Aucune conversation", message: "Écrivez à quelqu'un pour démarrer une discussion.")
                        NavigationLink(value: Route.newMessage) {
                            Text("Nouveau message").font(.headline).foregroundStyle(.white)
                                .padding(.horizontal, 24).frame(height: 48)
                                .background(Nova.gradient, in: Capsule())
                        }
                    }
                } else {
                    List {
                        ForEach(filtered) { c in
                            NavigationLink(value: Route.chat(c.id, c.isGroup ? nil : otherMember(c)?.profiles)) {
                                row(c)
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(.white.opacity(0.08))
                        }
                        Color.clear.frame(height: 90).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .refreshable { await load() }
                }
            }
        }
        .navigationTitle("Messages")
        .novaNavBar()
        .searchable(text: $query, prompt: "Rechercher une conversation")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    NavigationLink(value: Route.newMessage) { Label("Nouveau message", systemImage: "square.and.pencil") }
                    Button("Nouveau groupe", systemImage: "person.2.badge.plus") { showGroupCreate = true }
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .accessibilityLabel("Nouveau message ou nouveau groupe")
            }
        }
        .sheet(isPresented: $showGroupCreate) {
            GroupCreateView { convId in
                showGroupCreate = false
                Task { await load() }
                if router.tab == .messages {
                    var path = router.messages
                    path.append(Route.chat(convId, nil))
                    router.messages = path
                } else {
                    router.push(.chat(convId, nil))
                }
            }
        }
        .miniNovaTip(.messages)
        .task { await load() }
        .task { await listen() }
    }

    private func otherMember(_ c: Conversation) -> Member? {
        c.conversationMembers.first { $0.userId != session.userId } ?? c.conversationMembers.first
    }

    private func isUnread(_ c: Conversation) -> Bool {
        guard let mine = c.conversationMembers.first(where: { $0.userId == session.userId }) else { return false }
        return c.lastMessageAt > mine.lastReadAt.addingTimeInterval(1) && !c.lastMessagePreview.isEmpty
    }

    private func row(_ c: Conversation) -> some View {
        let other = otherMember(c)?.profiles
        let unread = isUnread(c)
        let title = c.isGroup ? (c.title ?? "Groupe") : (other?.name ?? "Conversation")
        return HStack(spacing: 12) {
            if c.isGroup {
                ZStack {
                    Circle().fill(LinearGradient(colors: [Nova.violet, Nova.blue], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 54, height: 54)
                    Image(systemName: "person.2.fill").foregroundStyle(.white).font(.system(size: 20))
                }
                .overlay(alignment: .bottomTrailing) { if unread { Circle().fill(Nova.cyan).frame(width: 12, height: 12).offset(x: 2, y: 2) } }
            } else {
                Avatar(url: other?.avatarURL, name: other?.name ?? "?", size: 54, ring: unread)
                    .overlay(alignment: .bottomTrailing) { OnlineDot(userId: other?.id, size: 15).offset(x: -1, y: -1) }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(title).font(.system(size: 17, weight: unread ? .bold : .semibold)).foregroundStyle(.white)
                    if !c.isGroup, let other { RoleBadgeView(userId: other.id, verified: other.isVerified, size: 12) }
                    Spacer()
                    Text(relativeTime(c.lastMessageAt)).font(.caption).foregroundStyle(unread ? Nova.cyan : Nova.secondary)
                }
                HStack {
                    Text(c.lastMessagePreview.isEmpty
                        ? (c.isGroup ? "Groupe · " + c.conversationMembers.compactMap(\.profiles?.name).joined(separator: ", ") : "Nouvelle conversation")
                        : c.lastMessagePreview)
                        .font(.subheadline).lineLimit(1)
                        .foregroundStyle(unread ? .white : Nova.secondary)
                    Spacer()
                    if unread { Circle().fill(Nova.gradient).frame(width: 10, height: 10) }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func load() async {
        error = nil
        do {
            conversations = try await API.conversations()
            PresenceCenter.shared.watch(conversations.compactMap { otherMember($0)?.profiles?.id }, key: "conversations")
        } catch {
            self.error = friendlyMessage(error)
        }
        loading = false
    }

    private func listen() async {
        guard let uid = session.userId else { return }
        let channel = Supa.base.channel("conv-list-\(uid.uuidString.lowercased())-\(UUID().uuidString.prefix(6))")
        let inserts = channel.postgresChange(InsertAction.self, schema: "public", table: "messages")
        do { try await channel.subscribeWithError() } catch { return }
        for await _ in inserts {
            await load()
            await badges.refresh(userId: uid)
        }
        await channel.unsubscribe()
    }
}

struct NewMessageView: View {
    @Environment(AppSession.self) private var session
    @Environment(Router.self) private var router
    @State private var query = ""
    @State private var results: [Profile] = []
    @State private var loading = false
    @State private var error: String?
    @State private var opening: UUID?
    @State private var showGroupCreate = false

    var body: some View {
        ZStack {
            Nova.bg.ignoresSafeArea()
            List {
                if let error { ErrorBanner(message: error).listRowBackground(Color.clear) }
                ForEach(results.filter { $0.id != session.userId }) { p in
                    Button { open(p) } label: {
                        HStack(spacing: 12) {
                            Avatar(url: p.avatarURL, name: p.name, size: 46)
                            VStack(alignment: .leading) {
                                Text(p.name).font(.headline).foregroundStyle(.white)
                                Text("@\(p.username)").font(.subheadline).foregroundStyle(Nova.secondary)
                            }
                            Spacer()
                            if opening == p.id { ProgressView().tint(.white) }
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .overlay {
                if loading { ProgressView().tint(Nova.secondary) }
                else if results.isEmpty && !query.isEmpty && error == nil {
                    EmptyState(icon: "person.fill.questionmark", title: "Aucun résultat", message: "Essayez un autre nom ou pseudo.")
                }
            }
        }
        .navigationTitle("Nouveau message")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nouveau groupe", systemImage: "person.2.badge.plus") { showGroupCreate = true }
                    .labelStyle(.iconOnly).accessibilityLabel("Nouveau groupe")
            }
        }
        .sheet(isPresented: $showGroupCreate) {
            GroupCreateView { convId in
                showGroupCreate = false
                var path = router.messages
                if !path.isEmpty { path.removeLast() }
                path.append(Route.chat(convId, nil))
                if router.tab == .messages { router.messages = path } else { router.push(.chat(convId, nil)) }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Nom ou @pseudo")
        .task(id: query) { await search() }
    }

    private func search() async {
        error = nil
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            results = (try? await API.recentProfiles(excluding: session.userId)) ?? []
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        if Task.isCancelled { return }
        loading = true
        do { results = try await API.searchProfiles(query) } catch { self.error = friendlyMessage(error) }
        loading = false
    }

    private func open(_ p: Profile) {
        opening = p.id
        Task {
            do {
                let conv = try await API.directConversation(with: p.id)
                var path = router.messages
                if !path.isEmpty { path.removeLast() }
                path.append(Route.chat(conv, p))
                if router.tab == .messages { router.messages = path } else { router.push(.chat(conv, p)) }
            } catch {
                self.error = friendlyMessage(error)
            }
            opening = nil
        }
    }
}

/// Create a group conversation: title + several friends picked (multi-select) from
/// the people I follow, searchable like the new-message picker.
struct GroupCreateView: View {
    var onCreated: (UUID) -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var query = ""
    @State private var people: [Profile] = []
    @State private var selected: Set<UUID> = []
    @State private var loading = false
    @State private var creating = false
    @State private var error: String?

    private var canCreate: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !selected.isEmpty && !creating
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Nova.bg.ignoresSafeArea()
                List {
                    Section("Nom du groupe") {
                        TextField("Ex. : Voyage au Maroc", text: $title)
                            .foregroundStyle(.white).listRowBackground(Color.clear)
                    }
                    if let error { ErrorBanner(message: error).listRowBackground(Color.clear) }
                    Section {
                        if loading && people.isEmpty { ProgressView().tint(Nova.secondary) }
                        else if people.isEmpty && query.isEmpty {
                            Text("Aucun ami à ajouter pour le moment.").foregroundStyle(Nova.secondary).listRowBackground(Color.clear)
                        } else if people.isEmpty && !query.isEmpty {
                            Text("Aucun résultat pour « \(query) ».").foregroundStyle(Nova.secondary).listRowBackground(Color.clear)
                        }
                        ForEach(people.filter { $0.id != session.userId }) { p in
                            Button { toggle(p) } label: {
                                HStack(spacing: 12) {
                                    Avatar(url: p.avatarURL, name: p.name, size: 46)
                                    VStack(alignment: .leading) {
                                        Text(p.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                                        Text("@\(p.username)").font(.subheadline).foregroundStyle(Nova.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: selected.contains(p.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selected.contains(p.id) ? Nova.cyan : Nova.secondary)
                                }
                            }
                            .listRowBackground(Color.clear)
                        }
                    } header: {
                        Text(selected.isEmpty ? "Choisir des amis" : "\(selected.count) ami\(selected.count > 1 ? "s" : "") sélectionné\(selected.count > 1 ? "s" : "")")
                    }
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
            }
            .navigationTitle("Nouveau groupe")
            .navigationBarTitleDisplayMode(.inline)
            .novaNavBar()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher un ami")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if creating { ProgressView().tint(.white) } else {
                        Button("Créer") { create() }.fontWeight(.semibold).disabled(!canCreate)
                    }
                }
            }
        }
        .task(id: query) { await search() }
    }

    private func toggle(_ p: Profile) {
        Haptics.soft()
        if selected.contains(p.id) { selected.remove(p.id) } else { selected.insert(p.id) }
    }

    private func search() async {
        error = nil
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            if let ids = try? await API.followingIds(), !ids.isEmpty {
                people = (try? await API.profiles(ids: ids)) ?? []
                if people.isEmpty { people = (try? await API.recentProfiles(excluding: session.userId)) ?? [] }
            } else {
                people = (try? await API.recentProfiles(excluding: session.userId)) ?? []
            }
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        if Task.isCancelled { return }
        loading = true
        do { people = try await API.searchProfiles(query) } catch { self.error = friendlyMessage(error) }
        loading = false
    }

    private func create() {
        guard canCreate else { return }
        creating = true
        error = nil
        Task {
            do {
                let id = try await API.createGroupConversation(
                    title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                    members: Array(selected))
                Haptics.success()
                onCreated(id)
            } catch {
                self.error = friendlyMessage(error)
                Haptics.error()
            }
            creating = false
        }
    }
}
