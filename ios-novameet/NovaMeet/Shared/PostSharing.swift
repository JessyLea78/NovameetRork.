import SwiftUI
import UIKit

/// Where a post may travel. Sharing never widens a post's audience:
/// a private post only offers nothing, the database re-checks every view of a shared post.
enum PostSharePolicy {
    /// Sending into a conversation: allowed for any post except private ones (the recipient
    /// still only sees the content if the post's own visibility lets them).
    static func canSendInChat(_ post: Post) -> Bool { !post.isPrivate }
    /// A link is useful for public or friends posts; the web page only shows public content.
    static func canLink(_ post: Post) -> Bool { !post.isPrivate }
    /// Re-sharing to a story: a public photo from a public account, or one of my own photos.
    static func canShareToStory(_ post: Post, me: UUID?) -> Bool {
        guard post.kind == "photo", post.media != nil else { return false }
        if post.userId == me { return true }
        return post.visibility == "public" && post.author?.isPrivate != true
    }
}

/// The share button of a post: conversation, story, copy link, iOS share sheet.
struct PostShareMenu: View {
    let post: Post
    var iconSize: CGFloat = 17
    /// Round labelled button used by the full-screen video feed.
    var column = false

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @State private var showChats = false
    @State private var storyImage: StoryShareImage?
    @State private var preparingStory = false

    var body: some View {
        Group {
            if post.isPrivate {
                Image(systemName: "lock.fill")
                    .font(.system(size: column ? 22 : iconSize - 2, weight: .medium))
                    .foregroundStyle(Nova.secondary)
                    .frame(width: column ? 70 : nil, height: column ? 70 : nil)
                    .accessibilityLabel("Publication privée : partage désactivé")
            } else {
                Menu {
                    if PostSharePolicy.canSendInChat(post) {
                        Button("Envoyer en message", systemImage: "paperplane") { showChats = true }
                    }
                    if PostSharePolicy.canShareToStory(post, me: session.userId) {
                        Button("Partager en story", systemImage: "plus.circle") { prepareStory() }
                    }
                    if PostSharePolicy.canLink(post) {
                        Button("Copier le lien", systemImage: "link") {
                            UIPasteboard.general.url = NovaLinks.post(post.id)
                            Task { await API.recordPostShare(post.id) }
                            Haptics.success()
                            toast.show("Lien copié.")
                        }
                        ShareLink(item: NovaLinks.post(post.id), subject: Text("NovaMeet"), message: Text(shareText(post))) {
                            Label("Plus d'options…", systemImage: "square.and.arrow.up")
                        }
                        .simultaneousGesture(TapGesture().onEnded { Task { await API.recordPostShare(post.id) } })
                    }
                } label: {
                    if column {
                        VStack(spacing: 3) {
                            Group {
                                if preparingStory { ProgressView().tint(.white) } else { Image(systemName: "paperplane") }
                            }
                            .font(.system(size: 22, weight: .medium)).foregroundStyle(.white)
                            Text("Partager").font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                        }
                        .frame(width: 70, height: 70)
                        .glass(35)
                    } else {
                        Group {
                            if preparingStory { ProgressView().tint(.white) } else { Image(systemName: "paperplane") }
                        }
                        .font(.system(size: iconSize, weight: .medium))
                        .frame(minWidth: 30, minHeight: 30)
                        .contentShape(Rectangle())
                    }
                }
                .accessibilityLabel("Partager")
            }
        }
        .sheet(isPresented: $showChats) {
            SharePostToChatSheet(post: post)
        }
        .fullScreenCover(item: $storyImage) { item in
            MediaEditorView(draft: .photo(item.image), initialLook: FilterLook(), purpose: .story,
                            retakeTitle: "Annuler", onRetake: { storyImage = nil }, onCancel: { storyImage = nil },
                            onFinish: { draft, visibility in
                let uid = session.userId
                let toast = toast
                storyImage = nil
                Task { await StoryPublisher.shared.publish(draft, visibility: visibility ?? "public", userId: uid, toast: toast) }
            })
        }
    }

    private func prepareStory() {
        guard let ref = post.media, !preparingStory else { return }
        preparingStory = true
        Task {
            defer { preparingStory = false }
            do {
                let url = try await MediaURLStore.shared.url(for: ref)
                let (data, _) = try await URLSession.shared.data(from: url)
                guard let img = UIImage(data: data) else { throw NovaError("Image indisponible.") }
                storyImage = StoryShareImage(image: img)
            } catch { toast.error(error) }
        }
    }
}

struct StoryShareImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Picks one of my conversations and sends the post as a card (with an optional note).
struct SharePostToChatSheet: View {
    let post: Post
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @Environment(\.dismiss) private var dismiss
    @State private var conversations: [Conversation] = []
    @State private var loading = true
    @State private var error: String?
    @State private var note = ""
    @State private var sentTo: Set<UUID> = []
    @State private var sending: UUID?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextField("", text: $note, prompt: Text("Ajouter un mot (facultatif)").foregroundStyle(.white.opacity(0.45)))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(height: 46)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(16)
                if post.visibility == "friends" {
                    Label("Publication réservée aux amis : seuls vos amis pourront l'ouvrir.", systemImage: "person.2.fill")
                        .font(.caption).foregroundStyle(Nova.secondary)
                        .padding(.horizontal, 16).padding(.bottom, 8)
                }
                if loading {
                    ProgressView().tint(Nova.secondary).frame(maxHeight: .infinity)
                } else if let error {
                    ErrorBanner(message: error).padding().frame(maxHeight: .infinity, alignment: .top)
                } else if conversations.isEmpty {
                    EmptyState(icon: "bubble.left.and.bubble.right", title: "Aucune conversation", message: "Écrivez d'abord à quelqu'un depuis son profil.")
                        .frame(maxHeight: .infinity)
                } else {
                    List(conversations) { c in
                        let other = c.conversationMembers.first { $0.userId != session.userId }?.profiles
                        HStack(spacing: 12) {
                            Avatar(url: other?.avatarURL, name: other?.name ?? "?", size: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(other?.name ?? "Conversation").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                if let u = other?.username { Text("@\(u)").font(.caption).foregroundStyle(Nova.secondary) }
                            }
                            Spacer()
                            if sentTo.contains(c.id) {
                                Label("Envoyé", systemImage: "checkmark").font(.caption.weight(.semibold)).foregroundStyle(Nova.mint)
                            } else {
                                Button {
                                    send(to: c)
                                } label: {
                                    Group {
                                        if sending == c.id { ProgressView().tint(.white) } else { Text("Envoyer") }
                                    }
                                    .font(.caption.weight(.bold)).foregroundStyle(.white)
                                    .frame(width: 84, height: 34)
                                    .background(Nova.gradient, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(sending != nil)
                            }
                        }
                        .listRowBackground(Color.clear)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Nova.bg)
            .navigationTitle("Envoyer à…")
            .navigationBarTitleDisplayMode(.inline)
            .novaNavBar()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() }.foregroundStyle(Nova.cyan) }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Nova.bg)
        .task { await load() }
    }

    private func load() async {
        do { conversations = try await API.conversations() } catch { self.error = friendlyMessage(error) }
        loading = false
    }

    private func send(to c: Conversation) {
        sending = c.id
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { sending = nil }
            do {
                try await API.sharePost(post.id, to: c.id, note: text.isEmpty ? SharedPostCard.placeholderBody : String(text.prefix(1000)))
                API.notifyPush(conversation: c.id)
                sentTo.insert(c.id)
                Haptics.success()
            } catch { toast.error(error) }
        }
    }
}

/// Card shown in a conversation for a shared post. Content loads through RLS:
/// if the recipient may not see the post (private, friends only, blocked, deleted) it says so.
struct SharedPostCard: View {
    static let placeholderBody = "📎 Publication partagée"
    let postId: UUID
    @Environment(Router.self) private var router
    @State private var post: Post?
    @State private var state: LoadState = .loading
    enum LoadState { case loading, ready, unavailable }

    var body: some View {
        Button {
            if let post { router.push(.post(post)) }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                switch state {
                case .loading:
                    ZStack { Nova.surface; ProgressView().tint(Nova.secondary) }.frame(height: 120)
                case .unavailable:
                    HStack(spacing: 10) {
                        Image(systemName: "eye.slash").foregroundStyle(Nova.secondary)
                        Text("Publication indisponible ou réservée").font(.footnote).foregroundStyle(Nova.secondary)
                    }
                    .padding(14)
                case .ready:
                    if let post {
                        HStack(spacing: 8) {
                            Avatar(url: post.author?.avatarURL, name: post.author?.name ?? "?", size: 26)
                            Text(post.author?.name ?? "").font(.caption.weight(.semibold)).foregroundStyle(.white)
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        if let ref = post.media {
                            Group {
                                if post.isVideo {
                                    ZStack {
                                        Color.black
                                        Image(systemName: "play.fill").font(.title2).foregroundStyle(.white)
                                    }
                                } else {
                                    MediaImage(ref: ref, fit: true)
                                }
                            }
                            .frame(height: 200)
                        }
                        if !post.caption.isEmpty {
                            Text(post.caption).font(.footnote).foregroundStyle(.white).lineLimit(3)
                                .padding(10)
                        }
                    }
                }
            }
            .frame(width: 230, alignment: .leading)
            .background(Color.white.opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .disabled(post == nil)
        .accessibilityLabel(post.map { "Publication de \($0.author?.name ?? "")" } ?? "Publication partagée")
        .task(id: postId) {
            if let p = try? await API.post(postId) { post = p; state = .ready } else { state = .unavailable }
        }
    }
}

/// Opened from a NovaMeet link: loads the post through RLS and explains when it cannot be shown.
struct SharedPostView: View {
    let postId: UUID
    @State private var post: Post?
    @State private var loading = true
    @State private var failed = false
    @State private var engagement = PostEngagement()

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.5)
            if loading {
                ProgressView().tint(Nova.secondary)
            } else if let post {
                ScrollView {
                    PostCard(post: post, engagement: engagement) { self.post = nil }
                        .padding(.horizontal, 12).padding(.vertical, 16)
                }
            } else {
                EmptyState(icon: failed ? "wifi.exclamationmark" : "eye.slash",
                           title: failed ? "Connexion impossible" : "Publication indisponible",
                           message: failed ? "Vérifiez votre connexion et réessayez."
                                           : "Elle a été supprimée, elle est réservée à certaines personnes, ou son auteur n'est pas accessible.")
                    .padding(24)
            }
        }
        .navigationTitle("Publication")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task {
            do {
                post = try await API.post(postId)
                if let post { await engagement.load(for: [post]) }
            } catch { failed = true }
            loading = false
        }
    }
}
