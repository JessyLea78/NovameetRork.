import SwiftUI

/// Nova Rewards (black/gold, founders/OWNER only): real account statistics,
/// inactive Nova Coins wallet. Monetisation is NOT active — nothing is promised.
struct NovaRewardsView: View {
    @Environment(AppSession.self) private var session
    @State private var roles = RoleCenter.shared
    @State private var last30: ProfileStats?
    @State private var allTime: ProfileStats?
    @State private var referrals: ReferralStatsData?
    @State private var balance: Int64 = 0
    @State private var ledger: [CoinLedgerRow] = []
    @State private var network30: ProfileStats?
    @State private var networkAll: ProfileStats?
    @State private var networkCount = 0
    @State private var loaded = false
    @State private var failed = ""

    private var statsId: UUID { session.userId ?? session.accountId ?? UUID() }

    var body: some View {
        ZStack {
            Nova.founderBg.ignoresSafeArea()
            if !roles.isFounder {
                EmptyState(icon: "lock.shield.fill", title: "Réservé aux membres fondateurs",
                           message: "Nova Rewards est accessible uniquement aux 100 premiers membres fondateurs de NovaMeet.")
            } else {
                content
            }
        }
        .navigationTitle("Nova Rewards")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task(id: session.accountId) {
            await roles.refresh(accountId: session.accountId)
            await load()
        }
        .refreshable { await load() }
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: 20) {
                if !failed.isEmpty { ErrorBanner(message: failed) }

                VStack(spacing: 8) {
                    Image(systemName: "creditcard.fill").font(.system(size: 30)).foregroundStyle(Nova.founderGold)
                    Text("Programme de rémunération — Bientôt disponible. La monétisation n’est pas encore activée.")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(18)
                .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Nova.founderGold.opacity(0.35), lineWidth: 1))

                statSection("30 derniers jours", last30)
                statSection("Depuis la création du compte", allTime)

                if roles.isOwner {
                    statSection("\(networkCount > 0 ? "\(networkCount)" : "13") profils officiels · 30 derniers jours (cumul)", network30)
                    statSection("\(networkCount > 0 ? "\(networkCount)" : "13") profils officiels · depuis la création (cumul)", networkAll)
                }

                if roles.hasFounderReferral {
                    card("Parrainages") {
                        if let r = referrals {
                            row("Total", "\(r.total)")
                            row("En attente de validation", "\(r.pending)")
                            row("Validés", "\(r.validated)")
                            row("Refusés", "\(r.rejected)")
                        } else { row("Parrainages", "—") }
                    }
                }

                walletCard
            }
            .padding(20)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
    }

    private func statSection(_ title: String, _ s: ProfileStats?) -> some View {
        card(title) {
            if let s {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    tile("Vues", compactCount(s.post_views + s.video_views), "eye.fill")
                    tile("Abonnés", compactCount(s.followers), "person.2.fill")
                    tile("Publications", compactCount(s.posts), "photo.fill")
                    tile("Interactions", compactCount(s.likes + s.comments), "heart.fill")
                    tile("Partages", compactCount(s.shares), "square.and.arrow.up.fill")
                    tile("Nouveaux abonnés", compactCount(s.new_followers), "person.badge.plus.fill")
                }
            } else if loaded {
                Text("Statistiques indisponibles pour le moment. Tirez vers le bas pour réessayer.")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.7))
            } else {
                HStack(spacing: 10) { ProgressView().tint(Nova.founderGold); Text("Chargement de vos statistiques…").foregroundStyle(.white.opacity(0.7)) }
            }
        }
    }

    private var walletCard: some View {
        card("Portefeuille Nova Coins") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(balance)").font(.system(size: 34, weight: .bold)).foregroundStyle(Nova.founderGold)
                Text("Nova Coins").foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text("Inactif").font(.caption.weight(.bold)).foregroundStyle(Nova.founderBg)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Nova.secondary, in: Capsule())
            }
            Text("Règle envisagée : 100 parrainages authentiques validés = 1 000 Nova Coins. Cette règle n’est pas encore en vigueur.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.7))
            Text("Utilisables uniquement dans NovaWorld lorsqu’il sera disponible. Aucune conversion en argent, aucun achat : le portefeuille est inactif.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.7))
            Button {} label: {
                Text("Portefeuille inactif").font(.headline).foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .background(Color.white.opacity(0.06), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            }
            .disabled(true)
            .accessibilityHint("Le portefeuille Nova Coins n’est pas encore actif.")
            if ledger.isEmpty {
                Text("Aucun mouvement pour le moment.").font(.subheadline).foregroundStyle(.white.opacity(0.55))
            } else {
                Divider().background(Color.white.opacity(0.12))
                Text("Historique").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                ForEach(ledger) { entry in
                    HStack {
                        Text(entry.reason).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                        Spacer()
                        Text(entry.delta >= 0 ? "+\(entry.delta)" : "\(entry.delta)")
                            .foregroundStyle(entry.delta >= 0 ? Nova.mint : Nova.danger)
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    private func card(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline).foregroundStyle(Nova.founderGold)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Nova.founderGold.opacity(0.28), lineWidth: 1))
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack { Text(label).foregroundStyle(.white.opacity(0.75)); Spacer(); Text(value).font(.headline).foregroundStyle(.white) }
    }

    private func tile(_ label: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(label, systemImage: icon).font(.caption.weight(.semibold)).foregroundStyle(Nova.founderGold)
            Text(value).font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func load() async {
        guard roles.isFounder, session.accountId != nil else { return }
        async let s30 = API.profileStats(statsId, days: 30)
        async let sAll = API.profileStats(statsId, days: 36500)
        last30 = try? await s30
        allTime = try? await sAll
        if roles.hasFounderReferral { referrals = try? await FoundersAPI.referralStats() }
        else { referrals = nil }
        balance = await FoundersAPI.coinBalance()
        ledger = await FoundersAPI.coinLedger(accountId: session.accountId!)
        if roles.isOwner { await loadNetwork() }
        loaded = true
    }

    /// Sums the real stats of every identity the OWNER manages (account + editorial profiles).
    private func loadNetwork() async {
        if let a = try? await API.ownerNetworkStats(days: 30), let b = try? await API.ownerNetworkStats(days: 36500) {
            network30 = a; networkAll = b
            if let n = try? await session.identities().count { networkCount = n }
            return
        }
        guard let ids = try? await session.identities().map(\.id), !ids.isEmpty else { return }
        networkCount = ids.count
        var s30: [ProfileStats] = []
        var sAll: [ProfileStats] = []
        await withTaskGroup(of: (ProfileStats?, ProfileStats?).self) { group in
            for id in ids {
                group.addTask {
                    async let a = try? API.profileStats(id, days: 30)
                    async let b = try? API.profileStats(id, days: 36500)
                    return await (a, b)
                }
            }
            for await (a, b) in group {
                if let a { s30.append(a) }
                if let b { sAll.append(b) }
            }
        }
        network30 = s30.isEmpty ? nil : Self.sum(s30)
        networkAll = sAll.isEmpty ? nil : Self.sum(sAll)
    }

    private static func sum(_ list: [ProfileStats]) -> ProfileStats {
        var t = ProfileStats()
        for s in list {
            t.post_views += s.post_views; t.video_views += s.video_views
            t.profile_visits += s.profile_visits; t.followers += s.followers
            t.following += s.following; t.new_followers += s.new_followers
            t.likes += s.likes; t.comments += s.comments
            t.shares += s.shares; t.posts += s.posts
        }
        return t
    }
}
