import SwiftUI
import Charts

/// Statistics of a profile over 1, 7 or 30 days (server RPC `profile_stats`).
/// Visible only to the profile owner / the account managing it (server-enforced).
struct ProfileStatsView: View {
    let profileId: UUID

    @Environment(Router.self) private var router
    @State private var days = 7
    @State private var stats: ProfileStats?
    @State private var loading = true
    @State private var error: String?
    @State private var openingId: UUID?

    private static let periods: [(label: String, days: Int)] = [("Jour", 1), ("Semaine", 7), ("Mois", 30)]

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.5)
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Période", selection: $days) {
                        ForEach(Self.periods, id: \.days) { Text($0.label).tag($0.days) }
                    }
                    .pickerStyle(.segmented)
                    .tint(Nova.cyan)

                    if loading {
                        ProgressView().tint(.white).padding(.top, 40)
                    } else if let error {
                        VStack(spacing: 12) {
                            ErrorBanner(message: error)
                            Button("Réessayer") { Task { await load() } }
                                .buttonStyle(.bordered).tint(Nova.cyan)
                        }
                    } else if let stats {
                        content(stats)
                    }
                }
                .padding(16)
                .padding(.bottom, 40)
            }
            .refreshable { await load() }
        }
        .navigationTitle("Statistiques")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task(id: days) { await load() }
    }

    private func load() async {
        loading = true
        error = nil
        do {
            stats = try await API.profileStats(profileId, days: days)
        } catch {
            stats = nil
            // The server raises `forbidden` for anyone else: never show its raw text.
            self.error = "Statistiques indisponibles : elles sont visibles uniquement par le titulaire du profil ou le compte qui le gère. Vérifiez que vous gérez bien ce profil, puis réessayez."
        }
        loading = false
    }

    private var activityTotal: Int {
        guard let s = stats else { return 0 }
        return s.post_views + s.video_views + s.profile_visits + s.new_followers + s.likes + s.comments + s.shares
    }

    @ViewBuilder
    private func content(_ s: ProfileStats) -> some View {
        if activityTotal == 0 {
            EmptyState(icon: "chart.bar.xaxis", title: "Aucune donnée sur cette période",
                       message: "Aucune vue, visite ou interaction n'a été enregistrée sur la période choisie.")
        }

        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            card("Vues des publications", s.post_views, "eye", Nova.cyan)
            card("Vues vidéo", s.video_views, "play.rectangle", Nova.violet)
            card("Visites du profil", s.profile_visits, "person.crop.circle", Nova.blue)
            card("Abonnés", s.followers, "person.2", Nova.pink, detail: "+\(s.new_followers) sur la période")
            card("J'aime", s.likes, "heart", Nova.pink)
            card("Commentaires", s.comments, "bubble.right", Nova.blue)
            card("Partages", s.shares, "square.and.arrow.up", Nova.mint)
            card("Publications", s.posts, "square.stack.3d.up", Nova.secondary)
        }

        VStack(alignment: .leading, spacing: 4) {
            Text("Taux d'engagement").font(.subheadline).foregroundStyle(Nova.secondary)
            Text(String(format: "%.1f %%", s.engagement)).font(.system(size: 30, weight: .bold)).foregroundStyle(.white)
            Text("J'aime, commentaires et partages rapportés aux vues, sur la période.").font(.caption).foregroundStyle(Nova.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).glass(18)

        chartCard(s)
        topPosts(s)
    }

    private func card(_ title: String, _ value: Int, _ icon: String, _ tint: Color, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(tint).font(.caption.bold())
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(Nova.secondary).lineLimit(1)
            }
            Text(compactCount(value)).font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
            if let detail { Text(detail).font(.caption2).foregroundStyle(Nova.mint) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).glass(18)
    }

    private struct BarRow: Identifiable {
        let id = UUID()
        let label: String
        let value: Int
        let tint: Color
    }

    private func chartCard(_ s: ProfileStats) -> some View {
        let rows = [
            BarRow(label: "Vues publ.", value: s.post_views, tint: Nova.cyan),
            BarRow(label: "Vues vidéo", value: s.video_views, tint: Nova.violet),
            BarRow(label: "Visites", value: s.profile_visits, tint: Nova.blue),
            BarRow(label: "J'aime", value: s.likes, tint: Nova.pink),
            BarRow(label: "Comment.", value: s.comments, tint: Nova.mint),
            BarRow(label: "Partages", value: s.shares, tint: Nova.secondary),
        ]
        return VStack(alignment: .leading, spacing: 12) {
            Text("Comparaison sur la période").font(.headline).foregroundStyle(.white)
            if activityTotal == 0 {
                Text("Aucune donnée sur cette période").font(.subheadline).foregroundStyle(Nova.secondary)
            } else {
                Chart(rows) { row in
                    BarMark(x: .value("Type", row.label), y: .value("Valeur", row.value))
                        .foregroundStyle(row.tint)
                }
                .frame(height: 190)
                .chartXAxis {
                    AxisMarks(values: .automatic) { _ in
                        AxisValueLabel().foregroundStyle(Nova.secondary)
                        AxisGridLine().foregroundStyle(.white.opacity(0.08))
                    }
                }
                .chartYAxis {
                    AxisMarks { _ in
                        AxisValueLabel().foregroundStyle(Nova.secondary)
                        AxisGridLine().foregroundStyle(.white.opacity(0.08))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).glass(18)
    }

    @ViewBuilder
    private func topPosts(_ s: ProfileStats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Publications les plus appréciées").font(.headline).foregroundStyle(.white)
            if s.top_posts.isEmpty {
                Text("Aucune publication pour le moment.").font(.subheadline).foregroundStyle(Nova.secondary)
            }
            ForEach(Array(s.top_posts.prefix(5).enumerated()), id: \.element.id) { index, p in
                Button { open(p) } label: {
                    HStack(spacing: 12) {
                        Text("\(index + 1)").font(.headline).foregroundStyle(Nova.cyan).frame(width: 22)
                        Image(systemName: p.kind == "video" ? "play.rectangle" : "photo").foregroundStyle(Nova.secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.caption?.isEmpty == false ? p.caption! : "(Sans légende)").foregroundStyle(.white).lineLimit(2)
                            Text("\(compactCount(p.view_count ?? 0)) vues · \(compactCount(p.like_count ?? 0)) j'aime · \(compactCount(p.comment_count ?? 0)) commentaires")
                                .font(.caption).foregroundStyle(Nova.secondary)
                        }
                        Spacer()
                        if openingId == p.id { ProgressView().tint(.white) }
                        else { Image(systemName: "chevron.right").font(.caption).foregroundStyle(Nova.secondary) }
                    }
                    .padding(12).glass(16)
                }
                .buttonStyle(PressableStyle())
                .disabled(openingId != nil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).glass(18)
    }

    private func open(_ p: TopPostStat) {
        guard openingId == nil else { return }
        openingId = p.id
        Haptics.tap()
        Task {
            if let post = try? await API.post(p.id) {
                router.push(.post(post))
            } else {
                // Fallback screen fetches the post itself and says so if unavailable.
                router.push(.sharedPost(p.id))
            }
            openingId = nil
        }
    }
}
