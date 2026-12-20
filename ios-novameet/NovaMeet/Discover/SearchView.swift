import SwiftUI
import Supabase

struct SearchView: View {
    @Environment(AppSession.self) private var session

    enum Scope: String, CaseIterable, Identifiable {
        case people = "Personnes", posts = "Publications", tags = "Hashtags"
        var id: String { rawValue }
    }

    @State private var query = ""
    @State private var scope: Scope = .people
    @State private var people: [Profile] = []
    @State private var posts: [Post] = []
    @State private var suggestions: [Profile] = []
    @State private var suggestionOffset = 0
    @State private var canLoadMoreSuggestions = true
    @State private var loadingMoreSuggestions = false
    @State private var trending: [String] = []
    @State private var loading = false
    @State private var error: String?

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        List {
            if let error { ErrorBanner(message: error).listRowBackground(Color.clear) }
            if trimmed.isEmpty {
                discover
            } else {
                switch scope {
                case .people: peopleResults
                case .posts: postResults
                case .tags: tagResults
                }
            }
            Color.clear.frame(height: 20).listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.5))
        .overlay { if loading { ProgressView().tint(Nova.secondary) } }
        .navigationTitle("Rechercher")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Personnes, villes, pays, langues, #tags")
        .searchScopes($scope) {
            ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
        }
        .task { await loadDiscover() }
        .task(id: "\(query)|\(scope.rawValue)") { await search() }
    }

    @ViewBuilder
    private var discover: some View {
        Section {
            NavigationLink(value: Route.passport) {
                Label("Explorer par pays et par langue", systemImage: "globe.europe.africa.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            }
            .listRowBackground(Color.clear)
        }
        if !trending.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(trending, id: \.self) { tag in
                            NavigationLink(value: Route.hashtag(tag)) {
                                Text("#\(tag)").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    .padding(.horizontal, 14).frame(height: 36).glass(18)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .listRowBackground(Color.clear)
            } header: { sectionHeader("Tendances") }
        }
        Section {
            if suggestions.isEmpty {
                Text("Aucune suggestion pour le moment.").foregroundStyle(Nova.secondary).listRowBackground(Color.clear)
            }
            ForEach(suggestions) { p in personRow(p) }
            if !suggestions.isEmpty && canLoadMoreSuggestions {
                Button {
                    Task { await loadSuggestions(reset: false) }
                } label: {
                    HStack(spacing: 8) {
                        Text("Voir plus").font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan)
                        if loadingMoreSuggestions { ProgressView().controlSize(.small) }
                    }
                }
                .listRowBackground(Color.clear)
            }
        } header: { sectionHeader("Suggestions pour vous") }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text).font(.headline).foregroundStyle(.white).textCase(nil)
    }

    @ViewBuilder
    private var peopleResults: some View {
        if people.isEmpty && !loading {
            EmptyState(icon: "person.fill.questionmark", title: "Aucune personne trouvée", message: "Essayez un pseudo, un prénom, une ville ou un pays.")
                .listRowBackground(Color.clear)
        }
        ForEach(people) { p in personRow(p) }
    }

    @ViewBuilder
    private var postResults: some View {
        if posts.isEmpty && !loading {
            EmptyState(icon: "text.magnifyingglass", title: "Aucune publication", message: "Aucune légende ne contient « \(trimmed) ».")
                .listRowBackground(Color.clear)
        }
        ForEach(posts) { p in
            NavigationLink(value: Route.post(p)) {
                HStack(spacing: 12) {
                    Group {
                        if p.kind == "photo" { MediaImage(ref: p.media) }
                        else { ZStack { Nova.surface; Image(systemName: p.isVideo ? "play.fill" : "text.alignleft").foregroundStyle(.white) } }
                    }
                    .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.caption).lineLimit(2).foregroundStyle(.white)
                        Text("@\(p.author?.username ?? "") · \(relativeTime(p.createdAt))").font(.caption).foregroundStyle(Nova.secondary)
                    }
                }
            }
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private var tagResults: some View {
        let tag = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "#")).lowercased()
        if !tag.isEmpty {
            NavigationLink(value: Route.hashtag(tag)) {
                Label("Voir #\(tag)", systemImage: "number").foregroundStyle(.white)
            }
            .listRowBackground(Color.clear)
        }
        ForEach(trending.filter { $0.contains(tag) && $0 != tag }, id: \.self) { t in
            NavigationLink(value: Route.hashtag(t)) {
                Label("#\(t)", systemImage: "flame").foregroundStyle(.white)
            }
            .listRowBackground(Color.clear)
        }
    }

    private func personRow(_ p: Profile) -> some View {
        NavigationLink(value: Route.profile(p.id)) {
            HStack(spacing: 12) {
                Avatar(url: p.avatarURL, name: p.name, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(p.name).font(.headline).foregroundStyle(.white)
                        RoleBadgeView(userId: p.id, verified: p.isVerified, size: 12)
                        if p.placeName != nil { Text(p.flag).font(.subheadline) }
                    }
                    Text("@\(p.username)" + (p.locationText.map { " · \($0)" } ?? ""))
                        .font(.caption).foregroundStyle(Nova.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                LocalTimeChip(profile: p, compact: true)
            }
        }
        .listRowBackground(Color.clear)
    }

    private func loadDiscover() async {
        await loadSuggestions(reset: true)
        if let recent = try? await API.feed(limit: 60) {
            var counts: [String: Int] = [:]
            for p in recent { for t in p.hashtags { counts[t, default: 0] += 1 } }
            trending = counts.sorted { $0.value > $1.value }.prefix(12).map(\.key)
        }
    }

    /// Suggestions réelles, par pages : on exclut systématiquement soi-même, les personnes
    /// déjà suivies, les profils bloqués et les profils déjà affichés. Chaque « Voir plus »
    /// ajoute une page différente ; relancer la recherche renouvelle la liste.
    private func loadSuggestions(reset: Bool) async {
        if reset {
            suggestionOffset = 0
            canLoadMoreSuggestions = true
            suggestions = []
        } else {
            guard !loadingMoreSuggestions, canLoadMoreSuggestions else { return }
            loadingMoreSuggestions = true
        }
        defer { loadingMoreSuggestions = false }
        var excluded: [UUID] = []
        if let me = session.userId { excluded.append(me) }
        if let ids = try? await API.followingIds() { excluded += ids }
        if let blocked = try? await API.blocked() { excluded += blocked.compactMap(\.blockedId) }
        excluded += suggestions.map(\.id)
        let page = (try? await API.suggestions(offset: suggestionOffset, limit: 20, excluding: excluded)) ?? []
        if reset {
            suggestions = page
        } else {
            let known = Set(suggestions.map(\.id))
            suggestions += page.filter { !known.contains($0.id) }
        }
        suggestionOffset += 20
        canLoadMoreSuggestions = page.count >= 20
    }

    private func search() async {
        error = nil
        guard !trimmed.isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(300))
        if Task.isCancelled { return }
        loading = true
        do {
            switch scope {
            case .people:
                var found = try await API.searchProfiles(trimmed)
                let codes = SignUpFlowView.countries.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }.map(\.code)
                // Language names (« japonais », « espagnol ») find people who speak or learn them.
                let langs = SignUpFlowView.languages.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }.map(\.code)
                if !langs.isEmpty {
                    let speakers = try await API.languagePartners(spoken: langs, learning: langs, excluding: session.userId)
                    for p in speakers where !found.contains(where: { $0.id == p.id }) { found.append(p) }
                }
                if !codes.isEmpty {
                    let byCountry: [Profile] = try await Supa.client.from("profiles").select()
                        .in("country", values: Array(codes.prefix(20))).eq("show_location", value: true).limit(30).execute().value
                    for p in byCountry where !found.contains(where: { $0.id == p.id }) { found.append(p) }
                }
                people = found
            case .posts:
                posts = try await API.searchPosts(trimmed)
            case .tags:
                break
            }
        } catch {
            if !Task.isCancelled { self.error = friendlyMessage(error) }
        }
        loading = false
    }
}
