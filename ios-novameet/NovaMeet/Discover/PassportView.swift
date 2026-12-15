import SwiftUI

nonisolated struct CountryCount: Identifiable, Hashable, Sendable {
    let code: String
    let count: Int
    var id: String { code }
}

/// "Passeport": the cross-border heart of NovaMeet — your passport card, who is awake around the
/// world right now, language-exchange partners and the countries of the community.
struct PassportView: View {
    @Environment(AppSession.self) private var session
    @State private var world: [Profile] = []
    @State private var partners: [Profile] = []
    @State private var countries: [CountryCount] = []
    @State private var loading = true
    @State private var error: String?

    private var me: Profile? { session.profile }

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.8)
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let me { PassportCard(profile: me).padding(.horizontal, 16) }
                    if let error { ErrorBanner(message: error).padding(.horizontal, 16) }
                    worldNow
                    exchange
                    countryGrid
                }
                .padding(.top, 8)
                .padding(.bottom, 60)
            }
            .refreshable { await load() }
            if loading && world.isEmpty && countries.isEmpty { ProgressView().tint(Nova.secondary) }
        }
        .navigationTitle("Passeport")
        .navigationBarTitleDisplayMode(.large)
        .novaNavBar()
        .task { await load() }
    }

    // MARK: Le monde, maintenant

    private var sortedWorld: [Profile] {
        world.sorted { a, b in
            let aw = a.clock()?.isAwake ?? false, bw = b.clock()?.isAwake ?? false
            if aw != bw { return aw }
            return a.name < b.name
        }
    }

    @ViewBuilder
    private var worldNow: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Le monde, maintenant", subtitle: "L'heure qu'il est chez chacun, pour écrire au bon moment.")
            if world.isEmpty && !loading {
                Text("Suivez des membres d'autres pays pour voir leur heure ici.")
                    .font(.subheadline).foregroundStyle(Nova.secondary).padding(.horizontal, 20)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(sortedWorld) { p in
                            NavigationLink(value: Route.profile(p.id)) { ClockCard(profile: p) }
                                .buttonStyle(PressableStyle())
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollClipDisabled()
            }
        }
    }

    // MARK: Échange linguistique

    @ViewBuilder
    private var exchange: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Échange linguistique", subtitle: "Ils apprennent votre langue, ou parlent celle que vous apprenez.")
            if let me, me.learning.isEmpty && (me.spokenLanguages ?? []).isEmpty {
                NavigationLink(value: Route.editProfile) {
                    HStack(spacing: 12) {
                        Image(systemName: "character.bubble.fill").font(.title2).foregroundStyle(Nova.gradient)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ajoutez vos langues").font(.headline).foregroundStyle(.white)
                            Text("Langues parlées et apprises, pour trouver des partenaires d'échange.")
                                .font(.footnote).foregroundStyle(Nova.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Nova.secondary)
                    }
                    .padding(14).glass(20)
                }
                .buttonStyle(PressableStyle())
                .padding(.horizontal, 16)
            }
            if partners.isEmpty && !loading {
                Text("Aucun partenaire pour l'instant. Ils apparaîtront ici dès qu'un membre apprendra l'une de vos langues.")
                    .font(.subheadline).foregroundStyle(Nova.secondary).padding(.horizontal, 20)
            }
            VStack(spacing: 8) {
                ForEach(partners) { p in
                    NavigationLink(value: Route.profile(p.id)) { PartnerRow(profile: p, me: me) }
                        .buttonStyle(PressableStyle())
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: Pays

    @ViewBuilder
    private var countryGrid: some View {
        if !countries.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("Pays de la communauté", subtitle: "\(countries.count) pays représentés sur NovaMeet.")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(countries) { c in
                        NavigationLink(value: Route.country(c.code)) {
                            VStack(spacing: 6) {
                                Text(Borders.flag(c.code)).font(.system(size: 34))
                                Text(Borders.countryName(c.code) ?? c.code)
                                    .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                Text(c.count > 1 ? "\(c.count) membres" : "1 membre")
                                    .font(.caption2).foregroundStyle(Nova.secondary)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .glass(18, glow: c.code == me?.country)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.title3.bold()).foregroundStyle(.white)
            Text(subtitle).font(.footnote).foregroundStyle(Nova.secondary)
        }
        .padding(.horizontal, 20)
    }

    private func load() async {
        error = nil
        let uid = session.userId
        await session.loadProfile()
        do {
            async let c = API.countryCounts()
            async let f = API.followingIds()
            countries = try await c
            let following = (try? await f) ?? []
            var people = try await API.profiles(ids: following)
            if people.count < 6 {
                let recent = try await API.recentProfiles(excluding: uid)
                for p in recent where !people.contains(where: { $0.id == p.id }) { people.append(p) }
            }
            world = people.filter { $0.clock() != nil && $0.id != uid }
            if let me {
                partners = try await API.languagePartners(spoken: me.spoken, learning: me.learning, excluding: uid)
            }
        } catch {
            self.error = friendlyMessage(error)
        }
        loading = false
    }
}

/// The member's own passport: flag, place, local time and languages.
struct PassportCard: View {
    let profile: Profile

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("PASSEPORT NOVAMEET").font(.caption2.weight(.heavy)).tracking(1.6).foregroundStyle(Nova.cyan)
                    Text(profile.name).font(.title2.bold()).foregroundStyle(.white)
                    Text([profile.city, Borders.countryName(profile.country)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
                        .font(.subheadline).foregroundStyle(Nova.secondary)
                }
                Spacer()
                Text(profile.flag).font(.system(size: 46))
                    .shadow(color: Nova.cyan.opacity(0.5), radius: 12)
            }
            TimelineView(.everyMinute) { ctx in
                if let clock = LocalClock(profile.timezone, now: ctx.date) {
                    HStack(spacing: 6) {
                        Image(systemName: clock.symbol).foregroundStyle(clock.tint)
                        Text("Chez vous : \(clock.time)").monospacedDigit()
                        Text("· \(profile.timezone ?? "")").foregroundStyle(Nova.secondary).lineLimit(1)
                    }
                    .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                }
            }
            LanguageChips(spoken: profile.spoken, learning: profile.learning)
            if !profile.showLocation {
                Label("Votre ville, votre pays et votre heure locale sont masqués aux autres membres.", systemImage: "eye.slash")
                    .font(.caption).foregroundStyle(Nova.secondary)
            }
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(LinearGradient(colors: [Nova.blue.opacity(0.35), Nova.violet.opacity(0.28), Nova.surface], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "globe.europe.africa.fill")
                        .font(.system(size: 130)).foregroundStyle(.white.opacity(0.05)).offset(x: 20, y: 30)
                }
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Nova.gradient, lineWidth: 1).opacity(0.7))
        .shadow(color: Nova.violet.opacity(0.25), radius: 20, y: 8)
    }
}

/// "Parle" and "Apprend" language chips.
struct LanguageChips: View {
    let spoken: [String]
    let learning: [String]
    var highlight: Set<String> = []

    var body: some View {
        if !spoken.isEmpty || !learning.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if !spoken.isEmpty { row("Parle", spoken, color: Nova.cyan) }
                if !learning.isEmpty { row("Apprend", learning, color: Nova.violet) }
            }
        }
    }

    private func row(_ title: String, _ codes: [String], color: Color) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.caption.weight(.bold)).foregroundStyle(Nova.secondary).frame(width: 58, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(codes, id: \.self) { c in
                        Text(Borders.languageName(c))
                            .font(.caption.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(color.opacity(highlight.contains(c) ? 0.45 : 0.16), in: Capsule())
                            .overlay(Capsule().strokeBorder(color.opacity(0.5), lineWidth: highlight.contains(c) ? 1.5 : 0.5))
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A member's clock in the "Le monde, maintenant" carousel.
struct ClockCard: View {
    let profile: Profile
    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let clock = profile.clock(now: ctx.date)
            VStack(spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    Avatar(url: profile.avatarURL, name: profile.name, size: 58)
                        .overlay(Circle().strokeBorder((clock?.tint ?? Nova.secondary).opacity(0.9), lineWidth: 2).padding(-3))
                    Text(profile.flag).font(.system(size: 18)).offset(x: 4, y: 4)
                }
                Text(profile.firstName ?? profile.name).font(.footnote.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                if let clock {
                    HStack(spacing: 4) {
                        Image(systemName: clock.symbol).foregroundStyle(clock.tint)
                        Text(clock.time).monospacedDigit().foregroundStyle(.white)
                    }
                    .font(.caption.weight(.bold))
                    Text(clock.isAwake ? "Éveillé·e" : "Sûrement endormi·e")
                        .font(.caption2).foregroundStyle(clock.isAwake ? Nova.cyan : Nova.secondary)
                }
            }
            .frame(width: 104).padding(.vertical, 14)
            .glass(20)
            .opacity(clock?.isAwake == false ? 0.75 : 1)
            .accessibilityElement(children: .combine)
        }
    }
}

/// A language-exchange partner with the reason they match.
struct PartnerRow: View {
    let profile: Profile
    let me: Profile?

    private var teach: [String] { profile.learning.filter { (me?.spoken ?? []).contains($0) } }
    private var learn: [String] { profile.spoken.filter { (me?.learning ?? []).contains($0) } }

    var body: some View {
        HStack(spacing: 12) {
            Avatar(url: profile.avatarURL, name: profile.name, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(profile.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                    Text(profile.flag)
                }
                Text(reason).font(.caption).foregroundStyle(Nova.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            LocalTimeChip(profile: profile, compact: true)
        }
        .padding(12).glass(18)
    }

    private var reason: String {
        var parts: [String] = []
        if !teach.isEmpty { parts.append("Apprend " + teach.map(Borders.languageName).joined(separator: ", ")) }
        if !learn.isEmpty { parts.append("Parle " + learn.map(Borders.languageName).joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }
}

/// One country: its members (with their local time) and their latest posts.
struct CountryView: View {
    let code: String
    @Environment(AppSession.self) private var session
    @State private var people: [Profile] = []
    @State private var posts: [Post] = []
    @State private var engagement = PostEngagement()
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.7)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 6) {
                        Text(Borders.flag(code)).font(.system(size: 64)).shadow(color: Nova.cyan.opacity(0.5), radius: 16)
                        Text(Borders.countryName(code) ?? code).font(.largeTitle.bold()).foregroundStyle(.white)
                        Text(people.count > 1 ? "\(people.count) membres" : people.isEmpty ? "Aucun autre membre" : "1 membre")
                            .font(.subheadline).foregroundStyle(Nova.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.top, 8)
                    if let error { ErrorBanner(message: error).padding(.horizontal, 16) }
                    if !people.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(people) { p in
                                    NavigationLink(value: Route.profile(p.id)) { ClockCard(profile: p) }.buttonStyle(PressableStyle())
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                        .scrollClipDisabled()
                    }
                    Text("Publications").font(.title3.bold()).foregroundStyle(.white).padding(.horizontal, 20)
                    if loading { ProgressView().tint(Nova.secondary).frame(maxWidth: .infinity) }
                    else if posts.isEmpty {
                        EmptyState(icon: "globe", title: "Rien pour l'instant", message: "Aucune publication visible de ce pays pour le moment.")
                    }
                    ForEach(posts) { post in
                        PostCard(post: post, engagement: engagement) { withAnimation { posts.removeAll { $0.id == post.id } } }
                            .padding(.horizontal, 12)
                    }
                }
                .padding(.bottom, 60)
            }
            .refreshable { await load() }
        }
        .navigationTitle(Borders.countryName(code) ?? code)
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { await load() }
    }

    private func load() async {
        error = nil
        do {
            async let p = API.profiles(country: code, excluding: session.userId)
            async let f = API.posts(fromCountry: code)
            let members = try await p
            let recent = try await f
            people = members.filter(\.showLocation)
            // A member who hides their location never appears under a country.
            posts = recent.filter { $0.author?.showLocation == true }
            await engagement.load(for: posts)
        } catch { self.error = friendlyMessage(error) }
        loading = false
    }
}
