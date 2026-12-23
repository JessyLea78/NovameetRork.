import SwiftUI

/// Mes abonnés / mes abonnements (et ceux d'un profil ouvert).
///
/// Le compteur du profil ouvrait un écran vide : la liste est maintenant réellement lue
/// (liens `follows` page par page, puis profils), avec le nombre exact, l'ouverture de
/// chaque profil, la pagination au défilement et l'actualisation après un abonnement ou
/// un désabonnement.
struct FollowListView: View {
    enum Kind {
        case followers
        case following

        var title: String {
            switch self {
            case .followers: "Abonnés"
            case .following: "Abonnements"
            }
        }
        var empty: String {
            switch self {
            case .followers: "Personne ne vous suit encore."
            case .following: "Vous ne suivez encore personne."
            }
        }
        var icon: String {
            switch self {
            case .followers: "person.2.fill"
            case .following: "person.badge.plus"
            }
        }
        var tint: Color {
            switch self {
            case .followers: Nova.pink
            case .following: Nova.cyan
            }
        }
    }

    let userId: UUID
    let kind: Kind
    var isMe: Bool = false

    @State private var profiles: [Profile] = []
    @State private var total: Int?
    @State private var loading = true
    @State private var loadingMore = false
    @State private var reachedEnd = false
    @State private var error: String?

    private let pageSize = 30

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                header
                if loading {
                    ProgressView().tint(.white).padding(.top, 40)
                } else if let error {
                    ErrorBanner(message: error)
                        .padding(.horizontal, 16).padding(.top, 20)
                    Button("Réessayer") { Task { await load(reset: true) } }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Nova.cyan)
                        .padding(.top, 10)
                } else if profiles.isEmpty {
                    emptyState
                } else {
                    ForEach(profiles) { profile in
                        // Destination explicite : le profil s'ouvre réellement par-dessus la
                        // liste (retour = la liste, à sa position), sans passer par la table
                        // de routes qui renvoyait parfois sur l'onglet Profil.
                        NavigationLink {
                            UserProfileView(userId: profile.id)
                        } label: {
                            row(profile)
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(.white.opacity(0.08)).padding(.leading, 68)
                    }
                    if !reachedEnd {
                        HStack {
                            ProgressView().tint(.white).controlSize(.small)
                            Text("Chargement…").font(.caption).foregroundStyle(Nova.secondary)
                        }
                        .padding(.vertical, 18)
                        .task { await load(reset: false) }
                    }
                }
            }
            .padding(.bottom, 30)
        }
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.5))
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { if loading { await load(reset: true) } }
        .refreshable { await load(reset: true) }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: kind.icon).foregroundStyle(kind.tint)
            Text(verbatim: countText)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var countText: String {
        guard let total else { return kind.title }
        return total <= 1 ? "1 \(kind.title.lowercased())" : "\(total) \(kind.title.lowercased())"
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: kind.icon)
                .font(.system(size: 30))
                .foregroundStyle(Nova.secondary)
            Text(kind.empty)
                .font(.subheadline)
                .foregroundStyle(Nova.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
        .padding(.horizontal, 30)
    }

    private func row(_ profile: Profile) -> some View {
        HStack(spacing: 12) {
            Avatar(url: profile.avatarURL, name: profile.name, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("@\(profile.username)")
                    .font(.caption)
                    .foregroundStyle(Nova.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Nova.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    /// `reset` recharge la première page ; sinon on ajoute la page suivante.
    private func load(reset: Bool) async {
        if reset {
            loading = true
            reachedEnd = false
            error = nil
        } else {
            guard !loadingMore, !reachedEnd else { return }
            loadingMore = true
        }
        defer {
            loading = false
            loadingMore = false
        }
        do {
            if reset {
                let stats = try? await API.stats(userId)
                total = kind == .followers ? stats?.followers : stats?.following
            }
            let offset = reset ? 0 : profiles.count
            let ids: [UUID]
            if kind == .followers {
                ids = try await API.followerIds(of: userId, offset: offset, limit: pageSize)
            } else {
                ids = try await API.followingIds(of: userId, offset: offset, limit: pageSize)
            }
            let page = try await API.profilesInOrder(ids: ids)
            if reset {
                profiles = page
            } else {
                let known = Set(profiles.map(\.id))
                profiles += page.filter { !known.contains($0.id) }
            }
            reachedEnd = ids.count < pageSize
            if reachedEnd, total == nil { total = profiles.count }
        } catch {
            if reset {
                profiles = []
                self.error = friendlyMessage(error)
            }
        }
    }
}
