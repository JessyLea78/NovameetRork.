import SwiftUI
import Supabase

/// Nova Memories : mes publications du même jour/mois des années précédentes,
/// sinon celles d'il y a 1 mois et 1 an.
struct MemoriesView: View {
    @Environment(AppSession.self) private var session
    @State private var engagement = PostEngagement()
    @State private var sections: [(title: String, posts: [Post])] = []
    @State private var loading = true

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if loading { ProgressView().tint(.white).padding(.top, 40) }
                else if sections.allSatisfy({ $0.posts.isEmpty }) {
                    EmptyState(icon: "clock.arrow.circlepath", title: "Aucun souvenir pour le moment", message: "Vos publications réapparaîtront ici le même jour les années suivantes.")
                }
                ForEach(sections, id: \.title) { sec in
                    if !sec.posts.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(sec.title).font(.headline).foregroundStyle(.white).padding(.horizontal, 4)
                            ForEach(sec.posts) { p in PostCard(post: p, engagement: engagement) }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Nova.bg.ignoresSafeArea())
        .navigationTitle("Nova Memories")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        guard let uid = session.userId else { return }
        let cal = Calendar.current
        let now = Date()
        let comps = cal.dateComponents([.year, .month, .day], from: now)
        func dayWindow(year: Int, month: Int, day: Int) -> (Date, Date)? {
            var c = DateComponents(); c.year = year; c.month = month; c.day = day
            guard let s = cal.date(from: c) else { return nil }
            return (s, cal.date(byAdding: .day, value: 1, to: s) ?? s.addingTimeInterval(86400))
        }
        func fetch(_ w: (Date, Date)) async -> [Post] {
            (try? await Supa.client.from("posts").select(API.postSelect)
                .eq("user_id", value: uid.uuidString)
                .gte("created_at", value: API.iso(w.0)).lt("created_at", value: API.iso(w.1))
                .order("created_at", ascending: false).limit(30).execute().value) ?? []
        }
        var primary: [(String, [Post])] = []
        if let y = comps.year, let m = comps.month, let d = comps.day {
            for ago in 1...5 {
                if let w = dayWindow(year: y - ago, month: m, day: d) {
                    let posts = await fetch(w)
                    if !posts.isEmpty { primary.append(("\(y - ago)", posts)) }
                }
            }
        }
        var result = primary
        if primary.allSatisfy({ $0.1.isEmpty }) {
            // Repli : même jour du mois précédent et même jour il y a 1 an.
            var fallback: [(String, [Post])] = []
            if let lastMonth = cal.date(byAdding: .month, value: -1, to: now) {
                let c = cal.dateComponents([.year, .month, .day], from: lastMonth)
                if let w = dayWindow(year: c.year ?? now.year(), month: c.month ?? 1, day: c.day ?? 1) {
                    fallback.append(("Il y a 1 mois", await fetch(w)))
                }
            }
            if let lastYear = cal.date(byAdding: .year, value: -1, to: now) {
                let c = cal.dateComponents([.year, .month, .day], from: lastYear)
                if let w = dayWindow(year: c.year ?? now.year(), month: c.month ?? 1, day: c.day ?? 1) {
                    fallback.append(("Il y a 1 an", await fetch(w)))
                }
            }
            result = fallback
        }
        sections = result
        await engagement.load(for: result.flatMap { $0.1 })
    }
}

private extension Date {
    func year() -> Int { Calendar.current.component(.year, from: self) }
}
