import SwiftUI
import Supabase
import AVKit

/// Like/save state for a list of posts, with optimistic updates rolled back on server errors.
@Observable
final class PostEngagement {
    var liked: Set<UUID> = []
    var saved: Set<UUID> = []
    var collaborators: [UUID: [Profile]] = [:]
    var mediaByPost: [UUID: [PostMedia]] = [:]
    var likeDelta: [UUID: Int] = [:]
    var commentDelta: [UUID: Int] = [:]

    func load(for posts: [Post]) async {
        let ids = posts.map(\.id)
        async let l = API.likedIds(ids)
        async let s = API.savedIds(ids)
        async let c = API.collaboratorsByPost(ids)
        async let m = API.postMedia(for: ids)
        if let l = try? await l { liked.formUnion(l) }
        if let s = try? await s { saved.formUnion(s) }
        if let c = try? await c { collaborators.merge(c) { _, new in new } }
        if let m = try? await m { mediaByPost.merge(m) { _, new in new } }
    }

    func likeCount(_ post: Post) -> Int { max(0, post.likeCount + (likeDelta[post.id] ?? 0)) }
    func commentCount(_ post: Post) -> Int { max(0, post.commentCount + (commentDelta[post.id] ?? 0)) }

    func toggleLike(_ post: Post, toast: ToastCenter) {
        let on = !liked.contains(post.id)
        apply(post.id, like: on)
        Haptics.soft()
        Task {
            do { try await API.setLike(post.id, on: on) } catch {
                apply(post.id, like: !on)
                toast.error(error)
            }
        }
    }

    func forceLike(_ post: Post, toast: ToastCenter) {
        guard !liked.contains(post.id) else { return }
        toggleLike(post, toast: toast)
    }

    private func apply(_ id: UUID, like on: Bool) {
        if on { liked.insert(id) } else { liked.remove(id) }
        likeDelta[id, default: 0] += on ? 1 : -1
    }

    func toggleSave(_ post: Post, toast: ToastCenter) {
        let on = !saved.contains(post.id)
        if on { saved.insert(post.id) } else { saved.remove(post.id) }
        Haptics.soft()
        Task {
            do {
                try await API.setSave(post.id, on: on)
            } catch {
                if on { saved.remove(post.id) } else { saved.insert(post.id) }
                toast.error(error)
            }
        }
    }
}

struct PostCard: View {
    let post: Post
    let engagement: PostEngagement
    var onRemoved: (() -> Void)? = nil

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @Environment(Router.self) private var router
    @State private var photoTagProfiles: [UUID: Profile] = [:]
    @State private var currentPhotoTags: [PostPhotoTag] = []
    @State private var currentTaggedProfileIds: [UUID] = []
    @State private var showEditPhotoTags = false
    @State private var showComments = false
    @State private var showReport = false
    @State private var confirmDelete = false
    @State private var confirmBlock = false
    @State private var heartBurst = false
    @State private var onProfile: Bool?
    @State private var pinned: Bool?
    @State private var inviteCollab = false
    @State private var policy: String?

    private var isMine: Bool { post.userId == session.userId }
    private var showsOnProfile: Bool { onProfile ?? post.isOnProfile }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if !post.caption.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    CaptionText(text: post.caption)
                    TranslateLink(text: post.caption)
                }
                .padding(.horizontal, 16)
            }
            let carousel = engagement.mediaByPost[post.id] ?? post.mediaList
            if let carousel, carousel.count >= 2 {
                carouselView(carousel)
            } else if let ref = post.media {
                media(ref)
            }
            actions
        }
        .padding(.top, 14)
        .padding(.bottom, 8)
        .glass(24)
        .task(id: post.id) {
            currentPhotoTags = post.photoTags?.positionedTags ?? []
            currentTaggedProfileIds = post.taggedProfileIds ?? []
            await loadPhotoTagProfiles()
        }
        .sheet(isPresented: $showComments) {
            CommentsSheet(post: post) { delta in engagement.commentDelta[post.id, default: 0] += delta }
        }
        .sheet(isPresented: $showEditPhotoTags) {
            EditPhotoTagsSheet(post: post) { tags, ids in
                currentPhotoTags = tags
                currentTaggedProfileIds = ids
                Task { await loadPhotoTagProfiles() }
            }
        }
        .confirmationDialog("Signaler cette publication", isPresented: $showReport, titleVisibility: .visible) {
            ForEach(ReportReason.all, id: \.self) { reason in
                Button(reason) { report(reason) }
            }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog("Supprimer cette publication ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { delete() }
        } message: { Text("Cette action est définitive.") }
        .confirmationDialog("Bloquer @\(post.author?.username ?? "")?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Bloquer", role: .destructive) { block() }
        } message: { Text("Vous ne verrez plus ses publications et il ne pourra plus vous écrire.") }
    }

    private var header: some View {
        HStack(spacing: 10) {
            NavigationLink(value: Route.profile(post.userId)) {
                HStack(spacing: 10) {
                    Avatar(url: post.author?.avatarURL, name: post.author?.name ?? "?", size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(post.author?.name ?? "Utilisateur").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                            if let a = post.author { RoleBadgeView(userId: a.id, verified: a.isVerified, size: 15) }
                        }
                        if let collabs = engagement.collaborators[post.id], !collabs.isEmpty, let author = post.author {
                            Text("@\(author.username) et " + collabs.map { "@\($0.username)" }.joined(separator: ", "))
                                .font(.footnote.weight(.semibold)).foregroundStyle(Nova.cyan).lineLimit(1)
                        }
                        HStack(spacing: 4) {
                            Text(relativeTime(post.createdAt))
                            if post.visibility == "close_friends" {
                                Image(systemName: "star.circle.fill").accessibilityLabel("Amis proches")
                            } else if post.visibility == "friends" {
                                Image(systemName: "person.2.fill").accessibilityLabel("Amis")
                            } else if post.isPrivate {
                                Image(systemName: "lock.fill").accessibilityLabel("Privé")
                            }
                            if isMine && !showsOnProfile {
                                Image(systemName: "eye.slash").accessibilityLabel("Masquée du profil")
                            }
                            if post.author?.placeName != nil {
                                Text("·")
                                OriginLabel(profile: post.author)
                            }
                        }
                        .lineLimit(1)
                        .font(.footnote).foregroundStyle(Nova.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            Menu {
                if isMine {
                    Toggle(isOn: Binding(get: { showsOnProfile }, set: { setOnProfile($0) })) {
                        Label("Afficher sur mon profil", systemImage: "person.crop.square")
                    }
                    if post.kind == "photo" {
                        Button("Modifier les marquages photo", systemImage: "person.crop.circle.badge.plus") {
                            showEditPhotoTags = true
                        }
                    }
                    let isPinned = pinned ?? (post.pinnedAt != nil)
                    Button(isPinned ? "Désépingler du profil" : "Épingler sur mon profil", systemImage: isPinned ? "pin.slash" : "pin") { togglePin(!isPinned) }
                    Picker("Qui peut commenter", selection: Binding(get: { policy ?? post.commentsPolicy ?? "everyone" }, set: { setPolicy($0) })) {
                        Text("Tout le monde").tag("everyone")
                        Text("Mes abonnés").tag("followers")
                        Text("Amis mutuels").tag("mutuals")
                        Text("Personne").tag("off")
                    }
                    Button("Inviter un collaborateur", systemImage: "person.2.badge.plus") { inviteCollab = true }
                    Button("Supprimer", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } else {
                    Button("Republier", systemImage: "arrow.2.squarepath") {
                        Task { do { try await API.repost(post.id); Haptics.success(); toast.show("Republié") } catch { toast.show(friendlyMessage(error), error: true) } }
                    }
                    Button("Signaler", systemImage: "flag") { showReport = true }
                    Button("Masquer ses publications du fil", systemImage: "eye.slash") {
                        Task { do { try await API.hideInFeed(post.userId); toast.show("Publications de @\(post.author?.username ?? "") masquées de votre fil."); onRemoved?() } catch { toast.error(error) } }
                    }
                    Button("Bloquer @\(post.author?.username ?? "")", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Options")
        }
        .padding(.horizontal, 16)
        .sheet(isPresented: $inviteCollab) {
            FriendPickerSheet(title: "Collaborateur", actionTitle: "Inviter") { f in
                try await API.inviteCollaborator(post: post.id, user: f.id)
                return "Invitation envoyée à \(f.name)"
            }
        }
    }

    private func loadPhotoTagProfiles() async {
        guard post.kind == "photo" else {
            photoTagProfiles = [:]
            return
        }
        let ids = Array(Set(currentTaggedProfileIds + currentPhotoTags.map(\.profileId)))
        guard !ids.isEmpty else { photoTagProfiles = [:]; return }
        guard let profiles = try? await API.profiles(ids: ids) else { return }
        guard !Task.isCancelled else { return }
        photoTagProfiles = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })
    }

    @ViewBuilder
    private func media(_ ref: MediaRef) -> some View {
        ZStack {
            ResolvedMedia(ref: ref) { url in
                if post.isVideo {
                    InlineVideo(url: url)
                } else {
                    RemoteImage(url: url, contentMode: post.fillsFrame ? .fill : .fit)
                }
            }
            if post.kind == "photo", !currentPhotoTags.isEmpty {
                let tags = currentPhotoTags
                GeometryReader { geo in
                    ZStack {
                        ForEach(tags.filter(\.isNormalized)) { tag in
                            if let profile = photoTagProfiles[tag.profileId],
                               let point = PhotoTagPlacement.point(
                                x: tag.x, y: tag.y,
                                mediaAspect: post.mediaAspect ?? Double(post.displayAspect),
                                frame: geo.size, fill: post.fillsFrame) {
                                Button { router.push(.profile(profile.id)) } label: {
                                    Text("@\(profile.username)")
                                        .font(.caption2.weight(.bold)).foregroundStyle(.white)
                                        .padding(.horizontal, 8).padding(.vertical, 5)
                                        .background(.black.opacity(0.76), in: Capsule())
                                        .overlay(Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .position(point)
                            }
                        }
                    }
                }
            }
            if heartBurst {
                Image(systemName: "heart.fill")
                    .font(.system(size: 90))
                    .foregroundStyle(Nova.gradient)
                    .shadow(color: Nova.violet, radius: 20)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(post.displayAspect, contentMode: .fit)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 4)
        .onTapGesture(count: 2) {
            engagement.forceLike(post, toast: toast)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { heartBurst = true }
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                withAnimation { heartBurst = false }
            }
        }
    }

    @ViewBuilder
    private func carouselCell(_ item: PostMedia) -> some View {
        ZStack {
            ResolvedMedia(ref: item.media) { url in
                if item.isVideo { InlineVideo(url: url) }
                else { RemoteImage(url: url, contentMode: post.fillsFrame ? .fill : .fit) }
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(post.displayAspect, contentMode: .fit)
        .background(Color.black)
    }

    @ViewBuilder
    private func carouselView(_ items: [PostMedia]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(items) { item in
                    carouselCell(item)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity)
        .aspectRatio(post.displayAspect, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 4)
        .accessibilityLabel("Carrousel de \(items.count) éléments")
    }

    private var actions: some View {
        HStack(spacing: 22) {
            let liked = engagement.liked.contains(post.id)
            Button { engagement.toggleLike(post, toast: toast) } label: {
                Label(compactCount(engagement.likeCount(post)), systemImage: liked ? "heart.fill" : "heart")
                    .foregroundStyle(liked ? AnyShapeStyle(Nova.pink) : AnyShapeStyle(.white))
                    .symbolEffect(.bounce, value: liked)
            }
            .accessibilityLabel(liked ? "Je n'aime plus" : "J'aime")
            Button { showComments = true } label: {
                Label(compactCount(engagement.commentCount(post)), systemImage: "bubble.right")
            }
            .accessibilityLabel("Commentaires")
            Spacer()
            Button { engagement.toggleSave(post, toast: toast) } label: {
                Image(systemName: engagement.saved.contains(post.id) ? "bookmark.fill" : "bookmark")
            }
            .accessibilityLabel("Enregistrer")
            PostShareMenu(post: post)
        }
        .font(.system(size: 17, weight: .medium))
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
    }

    private func report(_ reason: String) {
        Task {
            do {
                try await API.report(user: post.userId, post: post.id, reason: reason)
                toast.show("Merci, votre signalement a été envoyé à la modération.")
            } catch { toast.error(error) }
        }
    }

    private func togglePin(_ on: Bool) {
        Haptics.soft()
        Task {
            do {
                try await API.setPinned(post.id, on)
                pinned = on
                toast.show(on ? "Publication épinglée en tête de votre profil." : "Publication désépinglée.")
            } catch { toast.error(error) }
        }
    }

    private func setPolicy(_ value: String) {
        let previous = policy
        policy = value
        Task {
            do { try await API.setCommentsPolicy(post.id, value); toast.show("Réglage des commentaires mis à jour.") }
            catch { policy = previous; toast.error(error) }
        }
    }

    private func setOnProfile(_ on: Bool) {
        let previous = showsOnProfile
        onProfile = on
        Haptics.soft()
        Task {
            do {
                try await API.setShowOnProfile(post.id, on)
                toast.show(on ? "Publication visible sur votre profil." : "Publication masquée de votre profil (toujours sur l'accueil).")
            } catch {
                onProfile = previous
                toast.error(error)
            }
        }
    }

    private func delete() {
        Task {
            do {
                try await API.deletePost(post.id)
                if let ref = post.media { await MediaService.remove(ref) }
                toast.show("Publication supprimée.")
                onRemoved?()
            } catch { toast.error(error) }
        }
    }

    private func block() {
        Task {
            do {
                try await API.block(post.userId)
                toast.show("@\(post.author?.username ?? "") est bloqué.")
                onRemoved?()
            } catch { toast.error(error) }
        }
    }
}

/// Text shared outside the app for a post (no media link: media is private).
func shareText(_ post: Post) -> String {
    let who = post.author.map { "@\($0.username)" } ?? "un membre"
    let caption = post.caption.trimmingCharacters(in: .whitespacesAndNewlines)
    return caption.isEmpty ? "Publication de \(who) sur NovaMeet" : "« \(caption) » — \(who) sur NovaMeet"
}

enum ReportReason {
    static let all = ["Contenu inapproprié", "Harcèlement ou intimidation", "Spam ou arnaque", "Faux compte", "Violence ou danger", "Autre"]
}

/// Caption with highlighted #hashtags and @mentions that navigate.
struct CaptionText: View {
    let text: String
    @Environment(Router.self) private var router

    var body: some View {
        Text(attributed)
            .font(.system(size: 16))
            .foregroundStyle(.white)
            .tint(Nova.cyan)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "novameet", url.host == "profile",
                      let username = url.pathComponents.dropFirst().first,
                      !username.isEmpty else { return .discarded }
                Task { @MainActor in
                    guard let profile = try? await API.profile(username: username) else { return }
                    router.push(.profile(profile.id))
                }
                return .handled
            })
    }

    private var attributed: AttributedString {
        var result = AttributedString()
        for (i, word) in text.split(separator: " ", omittingEmptySubsequences: false).enumerated() {
            if i > 0 { result += AttributedString(" ") }
            if word.hasPrefix("@") {
                let remainder = word.dropFirst()
                let username = remainder.prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." }
                if !username.isEmpty {
                    var mention = AttributedString("@\(username)")
                    mention.foregroundColor = Nova.cyan
                    mention.font = .system(size: 16, weight: .semibold)
                    mention.link = URL(string: "novameet://profile/\(username)")
                    result += mention
                    result += AttributedString(String(remainder.dropFirst(username.count)))
                    continue
                }
            }
            var piece = AttributedString(String(word))
            if word.hasPrefix("#") {
                piece.foregroundColor = Nova.cyan
                piece.font = .system(size: 16, weight: .semibold)
            }
            result += piece
        }
        return result
    }
}

/// Inline video for feed cards: la miniature de la vidéo est affichée en premier
/// (extraite de la vidéo puis mise en cache), puis lecture au toucher. Aucun carré noir.
struct InlineVideo: View {
    let url: URL
    @State private var player: AVPlayer?
    @State private var playing = false
    @SwiftUI.Environment(\SwiftUI.EnvironmentValues.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            VideoPosterImage(url: url)
            if let player {
                VideoPlayer(player: player).disabled(true)
                    .opacity(playing ? 1 : 0)
            }
            if !playing {
                Image(systemName: "play.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.white)
                    .frame(width: 70, height: 70)
                    .glass(35)
                    .shadow(color: .black.opacity(0.35), radius: 12)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if player == nil { player = AVPlayer(url: url) }
            playing.toggle()
            if playing, let player {
                MediaAudio.register(player)
                player.play()
            } else { player?.pause() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, playing { player?.pause(); playing = false }
        }
        .onDisappear { MediaAudio.stopPlayer(player); player = nil; playing = false }
    }
}
