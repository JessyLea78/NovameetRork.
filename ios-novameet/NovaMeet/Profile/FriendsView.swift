import SwiftUI

/// Espace « Amis », sur le système social existant (liens `follows`) : aucune table
/// ni migration nouvelle. Une « demande reçue » est un abonné non suivi en retour ;
/// accepter = suivre en retour (amis mutuels), refuser = retirer ce lien, comme le
/// blocage retire déjà un abonné. Les suggestions croisent les abonnements existants.
struct FriendsView: View {
    @Environment(AppSession.self) private var session
    @Environment(BadgeCenter.self) private var badges
    @Environment(ToastCenter.self) private var toast

    private enum FriendsTab: Int, CaseIterable {
        case requests, quick, suggestions

        var title: String {
            switch self {
            case .requests: "Demandes"
            case .quick: "Ajout rapide"
            case .suggestions: "Suggestions"
            }
        }

        var icon: String {
            switch self {
            case .requests: "person.badge.clock"
            case .quick: "person.badge.plus"
            case .suggestions: "sparkles"
            }
        }
    }

    @State private var tab: FriendsTab = .requests
    @State private var loading = true
    @State private var error: String?
    @State private var followingSet: Set<UUID> = []
    @State private var blockedSet: Set<UUID> = []
    @State private var pending: [Profile] = []
    @State private var quickRecents: [Profile] = []
    @State private var searchText = ""
    @State private var searchResults: [Profile] = []
    private struct CommonSuggestion: Identifiable {
        let profile: Profile
        let score: Int
        var id: UUID { profile.id }
    }

    @State private var common: [CommonSuggestion] = []
    @State private var friendsOfFriends: [Profile] = []
    @State private var discovery: [Profile] = []
    @State private var suggestionOffset = 0
    @State private var busyIds: Set<UUID> = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                segmentedHeader
                if loading {
                    ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 40)
                } else if let error, pending.isEmpty, quickRecents.isEmpty, common.isEmpty, discovery.isEmpty {
                    ErrorBanner(message: error)
                    retryButton.padding(.top, 10)
                } else {
                    switch tab {
                    case .requests: requestsSection
                    case .quick: quickSection
                    case .suggestions: suggestionsSection
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 30)
        }
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.5))
        .navigationTitle("Amis")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { await loadAll() }
        .refreshable { await loadAll() }
    }

    // MARK: - Header segmenté (même famille visuelle que les bulles de l'accueil)

    private var segmentedHeader: some View {
        HStack(spacing: 8) {
            ForEach(FriendsTab.allCases, id: \.self) { item in
                tabButton(item)
            }
        }
    }

    private func tabButton(_ item: FriendsTab) -> some View {
        let selected = tab == item
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { tab = item }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: item.icon)
                Text(item.title).lineLimit(1).minimumScaleFactor(0.75)
                if item == .requests, !pending.isEmpty {
                    Text(pending.count > 9 ? "9+" : "\(pending.count)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Nova.danger, in: Capsule())
                }
            }
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(selected ? Color.white : Nova.secondary)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background {
                if selected {
                    Capsule().fill(LinearGradient(colors: [Nova.cyan, Nova.blue], startPoint: .leading, endPoint: .trailing))
                } else {
                    Capsule().fill(Color.white.opacity(0.06))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
    }

    private var retryButton: some View {
        Button("Réessayer") { Task { await loadAll() } }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Nova.cyan)
    }

    // MARK: - 1. Demandes d'amis reçues

    private var requestsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "person.badge.clock", title: "Demandes d'amis")
                .tint(Nova.pink)
            if pending.isEmpty {
                emptyState(icon: "person.badge.clock",
                           text: "Aucune demande pour le moment. Les personnes qui vous suivent sans être suivies en retour apparaîtront ici.")
            } else {
                ForEach(pending) { profile in
                    requestRow(profile)
                }
            }
        }
    }

    private func requestRow(_ profile: Profile) -> some View {
        HStack(spacing: 10) {
            profileLink(profile, detail: nil)
            Spacer(minLength: 0)
            Button {
                accept(profile)
            } label: {
                actionLabel("Accepter", icon: "checkmark", gradient: true)
            }
            .buttonStyle(.plain)
            .disabled(busyIds.contains(profile.id))
            Button {
                decline(profile)
            } label: {
                actionLabel("Refuser", icon: "xmark", gradient: false)
            }
            .buttonStyle(.plain)
            .disabled(busyIds.contains(profile.id))
        }
        .padding(.vertical, 4)
    }

    private func actionLabel(_ title: String, icon: String, gradient: Bool) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(gradient ? Color.white : Nova.danger)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background {
                if gradient {
                    Capsule().fill(LinearGradient(colors: [Nova.cyan, Nova.blue], startPoint: .leading, endPoint: .trailing))
                } else {
                    Capsule().strokeBorder(Nova.danger.opacity(0.7), lineWidth: 1.2)
                }
            }
            .lineLimit(1)
    }

    // MARK: - 2. Ajout rapide

    private var quickSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "person.badge.plus", title: "Ajout rapide")
                .tint(Nova.cyan)
            NovaField(icon: "magnifyingglass", placeholder: "Rechercher une personne…", text: $searchText)
            if searchText.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 {
                if searchResults.isEmpty {
                    Text("Aucun résultat. Essayez un prénom, un nom d'utilisateur ou une ville.")
                        .font(.caption)
                        .foregroundStyle(Nova.secondary)
                } else {
                    ForEach(searchResults) { profile in
                        personRow(profile, detail: nil)
                    }
                }
            } else {
                Text("Nouveaux sur NovaMeet").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                if quickRecents.isEmpty {
                    emptyState(icon: "person.badge.plus", text: "Aucun nouveau profil à découvrir pour le moment.")
                } else {
                    ForEach(quickRecents) { profile in
                        personRow(profile, detail: nil)
                    }
                }
            }
        }
        .task(id: searchText) { await runSearch() }
    }

    private func runSearch() async {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else {
            searchResults = []
            return
        }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        let rows = (try? await API.searchProfiles(query)) ?? []
        searchResults = rows.filter { $0.id != session.userId && !blockedSet.contains($0.id) }
    }

    // MARK: - 3. Suggestions d'amis

    private var suggestionsSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 8) {
                sectionHeader(icon: "sparkles", title: "Suggestions d'amis")
                    .tint(Nova.violet)
                Spacer()
                Button {
                    Task { await shuffleSuggestions() }
                } label: {
                    Label("Mélanger", systemImage: "shuffle")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Nova.cyan)
                }
                .buttonStyle(.plain)
            }

            if !common.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Amis en commun").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                    ForEach(common) { item in
                        personRow(item.profile, detail: "Amis en commun : \(item.score)")
                    }
                }
            }

            if !friendsOfFriends.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Amis d'amis").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                    ForEach(friendsOfFriends) { profile in
                        personRow(profile, detail: "Ami d'un de vos contacts")
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("Découvrir").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                if discovery.isEmpty {
                    emptyState(icon: "sparkles", text: "Aucun nouveau profil à découvrir pour le moment. Touchez « Mélanger » pour renouveler.")
                } else {
                    ForEach(discovery) { profile in
                        personRow(profile, detail: nil)
                    }
                }
            }
        }
    }

    // MARK: - Composants de lignes (réutilisent Avatar et le profil existants)

    private func sectionHeader(icon: String, title: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
        }
        .font(.subheadline.weight(.bold))
    }

    private func emptyState(icon: String, text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30))
                .foregroundStyle(Nova.secondary)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Nova.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 28)
        .padding(.horizontal, 24)
    }

    private func personRow(_ profile: Profile, detail: String?) -> some View {
        HStack(spacing: 10) {
            profileLink(profile, detail: detail)
            Spacer(minLength: 0)
            addButton(profile)
        }
        .padding(.vertical, 4)
    }

    private func profileLink(_ profile: Profile, detail: String?) -> some View {
        NavigationLink {
            UserProfileView(userId: profile.id)
        } label: {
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
                    if let detail {
                        Text(detail)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Nova.cyan)
                            .lineLimit(1)
                    } else if let location = profile.locationText {
                        Text(location)
                            .font(.caption2)
                            .foregroundStyle(Nova.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func addButton(_ profile: Profile) -> some View {
        Group {
            if followingSet.contains(profile.id) {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                    Text("Ami")
                }
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Nova.mint)
            } else {
                Button {
                    add(profile)
                } label: {
                    actionLabel("Ajouter", icon: "plus", gradient: true)
                }
                .buttonStyle(.plain)
                .disabled(busyIds.contains(profile.id))
            }
        }
    }

    // MARK: - Actions (liens `follows` existants uniquement)

    private func accept(_ profile: Profile) {
        busyIds.insert(profile.id)
        Task {
            do {
                try await API.setFollow(profile.id, on: true)
                followingSet.insert(profile.id)
                pending.removeAll { $0.id == profile.id }
                badges.pendingFriendRequests = pending.count
                toast.show("\(profile.name) fait maintenant partie de vos amis.")
            } catch {
                toast.error(error)
            }
            busyIds.remove(profile.id)
        }
    }

    private func decline(_ profile: Profile) {
        busyIds.insert(profile.id)
        Task {
            do {
                try await API.declineFollower(profile.id)
                pending.removeAll { $0.id == profile.id }
                badges.pendingFriendRequests = pending.count
                toast.show("Demande de \(profile.name) refusée.")
            } catch {
                toast.error(error)
            }
            busyIds.remove(profile.id)
        }
    }

    private func add(_ profile: Profile) {
        busyIds.insert(profile.id)
        Task {
            do {
                try await API.setFollow(profile.id, on: true)
                followingSet.insert(profile.id)
                toast.show("\(profile.name) ajouté à vos amis.")
            } catch {
                toast.error(error)
            }
            busyIds.remove(profile.id)
        }
    }

    // MARK: - Chargement (aucune écriture hors `follows`, aucune migration)

    private func excludedSet(me: UUID, following: Set<UUID>, pendingIds: [UUID]) -> Set<UUID> {
        var excluded = following
        excluded.formUnion(pendingIds)
        excluded.formUnion(blockedSet)
        excluded.insert(me)
        return excluded
    }

    private func loadAll() async {
        guard let me = session.userId else {
            loading = false
            return
        }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let following = try await API.followingIds()
            followingSet = Set(following)
            blockedSet = Set(((try? await API.blocked()) ?? []).map(\.blockedId))

            let followers = try await API.followerIds(of: me, offset: 0, limit: 100)
            let followerSet = Set(followers)
            let pendingIds = followers.filter { !followingSet.contains($0) }
            let pendingProfiles = try await API.profilesInOrder(ids: pendingIds)
            pending = pendingProfiles.filter { $0.id != me && !blockedSet.contains($0.id) }
            badges.pendingFriendRequests = pending.count

            let excluded = excludedSet(me: me, following: followingSet, pendingIds: pendingIds)

            // Amis d'amis : je pars des personnes mutualisées d'abord, puis de mes
            // abonnements, et je compte combien d'entre elles suivent chaque candidat.
            var seeds: [UUID] = []
            for id in following where followerSet.contains(id) && seeds.count < 12 {
                seeds.append(id)
            }
            if seeds.count < 12 {
                for id in following where !seeds.contains(id) && seeds.count < 12 {
                    seeds.append(id)
                }
            }
            var scores: [UUID: Int] = [:]
            for seed in seeds {
                let ids = (try? await API.followingIds(of: seed, offset: 0, limit: 30)) ?? []
                for id in ids where !excluded.contains(id) {
                    scores[id, default: 0] += 1
                }
            }
            let ranked = scores.sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key.uuidString < rhs.key.uuidString
            }
            let commonIds = ranked.filter { $0.value >= 2 }.prefix(10).map(\.key)
            var fofIds = ranked.filter { $0.value == 1 }.map(\.key)
            fofIds.shuffle()
            let candidateIds = Array(commonIds) + Array(fofIds.prefix(10))
            let candidateProfiles = try await API.profilesInOrder(ids: candidateIds)
            let byId = Dictionary(candidateProfiles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            common = commonIds.compactMap { id in
                byId[id].map { CommonSuggestion(profile: $0, score: scores[id] ?? 0) }
            }
            friendsOfFriends = fofIds.prefix(10).compactMap { byId[$0] }

            // Découverte : pages de suggestions existantes, mélangées à l'écran.
            let disc = (try? await API.suggestions(offset: suggestionOffset, limit: 20, excluding: Array(excluded))) ?? []
            let discoverySource = disc.isEmpty
                ? ((try? await API.recentProfiles(excluding: me)) ?? [])
                : disc
            discovery = Array(discoverySource.filter { !excluded.contains($0.id) }.shuffled().prefix(12))

            let recents = (try? await API.recentProfiles(excluding: me)) ?? []
            quickRecents = Array(recents.filter { !excluded.contains($0.id) }.prefix(12))
        } catch let caughtError {
            if pending.isEmpty && quickRecents.isEmpty && common.isEmpty && discovery.isEmpty {
                error = friendlyMessage(caughtError)
            }
        }
    }

    /// Renouvelle les suggestions : nouvelle page de découverte mélangée, amis d'amis remélangés.
    private func shuffleSuggestions() async {
        suggestionOffset += Int.random(in: 20...40)
        friendsOfFriends.shuffle()
        guard let me = session.userId else { return }
        var excluded = followingSet
        excluded.formUnion(Set(pending.map(\.id)))
        excluded.formUnion(blockedSet)
        excluded.insert(me)
        var disc = (try? await API.suggestions(offset: suggestionOffset, limit: 20, excluding: Array(excluded))) ?? []
        if disc.isEmpty {
            suggestionOffset = 0
            disc = (try? await API.suggestions(offset: 0, limit: 20, excluding: Array(excluded))) ?? []
        }
        if disc.isEmpty {
            disc = (try? await API.recentProfiles(excluding: me)) ?? []
        }
        discovery = Array(disc.filter { !excluded.contains($0.id) }.shuffled().prefix(12))
    }
}
