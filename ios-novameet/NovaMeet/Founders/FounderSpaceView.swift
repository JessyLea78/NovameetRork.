import SwiftUI
import Auth

/// Founder space (black/gold): sealed welcome letter on first opening, then the
/// founder card. Reserved to OWNER / founders (server-decided role).
struct FounderSpaceView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var roles = RoleCenter.shared
    @State private var foundersCount = 0
    @State private var remaining = 98
    @State private var opened = false
    @State private var showSpace = false
    @State private var showLetter = false
    @State private var twoFactor: String = ""

    private var accountKey: String { session.accountId?.uuidString.lowercased() ?? "anonyme" }
    private var seenKey: String { "founder.welcomeSeen.\(accountKey)" }
    private var isFounder: Bool { roles.isFounder }

    var body: some View {
        ZStack {
            Nova.founderBg.ignoresSafeArea()
            if !isFounder {
                EmptyState(icon: "lock.shield.fill", title: "Réservé aux membres fondateurs",
                           message: "L’Espace fondateur est accessible uniquement aux 100 premiers membres fondateurs de NovaMeet.")
            } else if showSpace {
                space
            } else {
                envelope
            }
        }
        .navigationTitle("Espace fondateur")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task(id: session.accountId) {
            await roles.refresh(accountId: session.accountId)
            if UserDefaults.standard.bool(forKey: seenKey) { showSpace = true }
            await loadOverview()
            await loadTwoFactor()
        }
        .sheet(isPresented: $showLetter) { letterSheet }
    }

    private func loadOverview() async {
        if let o = await FoundersAPI.overview() { foundersCount = o.members; remaining = o.remaining }
        else { foundersCount = await FoundersAPI.foundersCount(); remaining = max(0, 100 - foundersCount) }
    }

    // MARK: Sealed envelope (first opening)

    private var envelope: some View {
        ScrollView {
            VStack(spacing: 26) {
                Text("Invitation exclusive")
                    .font(.system(size: 13, weight: .semibold))
                    .tracking(3)
                    .foregroundStyle(Nova.founderGold)
                envelopeCard
                Text(FounderWelcome.letter)
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                Button {
                    openEnvelope()
                } label: {
                    Text("Découvrir mon espace fondateur")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Nova.founderBg)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Nova.founderGold, in: Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Découvrir mon espace fondateur")
            }
            .padding(24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }

    private var envelopeCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Nova.founderCard)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Nova.founderGold.opacity(0.55), lineWidth: 1.5))
            // flap, rotating open around its top edge
            VStack(spacing: 0) {
                Path { p in
                    p.move(to: .zero)
                    p.addLine(to: CGPoint(x: 330, y: 0))
                    p.addLine(to: CGPoint(x: 165, y: 110))
                    p.closeSubpath()
                }
                .fill(Nova.founderCard.opacity(0.95))
                .overlay(Path { p in
                    p.move(to: .zero); p.addLine(to: CGPoint(x: 330, y: 0)); p.addLine(to: CGPoint(x: 165, y: 110)); p.closeSubpath()
                }.stroke(Nova.founderGold.opacity(0.35), lineWidth: 1))
                .frame(width: 330, height: 110)
                .rotation3DEffect(.degrees(opened ? -165 : 0), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.9)
                Spacer()
            }
            .frame(width: 330, height: 220)
            // gold wax seal
            ZStack {
                Circle().fill(Nova.founderGold).frame(width: 64, height: 64)
                    .shadow(color: Nova.founderGold.opacity(0.45), radius: 10)
                Image(systemName: "crown.fill").font(.system(size: 26, weight: .bold)).foregroundStyle(Nova.founderBg)
            }
            .scaleEffect(opened ? 0.6 : 1)
            .opacity(opened ? 0 : 1)
        }
        .frame(width: 330, height: 220)
        .accessibilityHidden(true)
    }

    private func openEnvelope() {
        Haptics.success()
        UserDefaults.standard.set(true, forKey: seenKey)
        if reduceMotion {
            showSpace = true
            return
        }
        withAnimation(.easeInOut(duration: 0.9)) { opened = true }
        Task {
            try? await Task.sleep(for: .milliseconds(950))
            withAnimation(.easeInOut(duration: 0.4)) { showSpace = true }
        }
    }

    // MARK: Founder space

    private var space: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "crown.fill").font(.system(size: 34)).foregroundStyle(Nova.founderGold)
                        if roles.isOwner {
                            Image(systemName: "star.fill").font(.system(size: 18)).foregroundStyle(Nova.founderGold)
                                .accessibilityLabel("Étoile OWNER")
                        }
                    }
                    if roles.isOwner {
                        Text("OWNER · \(roles.badge.numberText ?? "001")/100")
                            .font(.system(size: 13, weight: .bold)).tracking(2)
                            .foregroundStyle(Nova.founderBg)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Nova.founderGold, in: Capsule())
                    }
                    Text("Bienvenue parmi les fondateurs")
                        .font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Text("Vous faites partie des 100 premiers membres fondateurs de NovaMeet.")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 8)

                founderCard(
                    title: "Nova Premium Édition Fondateur",
                    rows: [
                        ("Votre numéro personnel", roles.badge.numberText.map { "n° \($0)/100" } ?? "—"),
                        ("Membres fondateurs", "\(foundersCount)/100"),
                        ("Places restantes", "\(remaining)"),
                    ])

                founderCard(title: "Vos avantages", rows: []) {
                    benefit("Nova Premium Édition Fondateur", "Votre statut fondateur, à vie.")
                    benefit("Nova Rewards", "Vos statistiques et votre portefeuille Nova Coins quand le programme sera activé.")
                    benefit("Avantages exclusifs à venir", "De futurs avantages réservés aux 100 fondateurs, annoncés ici dès leur lancement.")
                    benefit("Aucune rémunération active", "Aucune rémunération n’est active actuellement. Un futur programme de monétisation pourra récompenser les créateurs éligibles lorsque celui-ci sera officiellement lancé.")
                }

                if roles.hasFounderReferral {
                    NavigationLink { FounderReferralBoardView() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.2.badge.plus.fill").foregroundStyle(Nova.founderGold)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Mon parrainage").font(.headline).foregroundStyle(.white)
                                Text("Votre lien personnel et vos résultats réels").font(.caption)
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Nova.founderGold.opacity(0.7))
                        }
                        .padding(16)
                        .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Nova.founderGold.opacity(0.35), lineWidth: 1))
                    }
                    .buttonStyle(PressableStyle())
                }

                NavigationLink(value: Route.myFounderInvitations) {
                    HStack(spacing: 12) {
                        Image(systemName: "envelope.badge.fill").foregroundStyle(Nova.founderGold)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Mes invitations fondateur").font(.headline).foregroundStyle(.white)
                            Text("Lire, accepter ou refuser une invitation adressée à ce compte").font(.caption).foregroundStyle(.white.opacity(0.6))
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Nova.founderGold.opacity(0.7))
                    }
                    .padding(16)
                    .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Nova.founderGold.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(PressableStyle())

                if roles.isOwner { ownerShortcuts }

                NavigationLink(value: Route.rewards) {
                    HStack(spacing: 12) {
                        Image(systemName: "creditcard.fill").foregroundStyle(Nova.founderGold)
                        Text("Accéder à Nova Rewards").font(.headline).foregroundStyle(.white)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Nova.founderGold.opacity(0.7))
                    }
                    .padding(16)
                    .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Nova.founderGold.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(PressableStyle())

                Button { showLetter = true } label: {
                    Label("Relire ma lettre", systemImage: "envelope.open.fill")
                        .font(.headline).foregroundStyle(Nova.founderGold)
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .background(Nova.founderCard, in: Capsule())
                        .overlay(Capsule().strokeBorder(Nova.founderGold.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(PressableStyle())
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await loadOverview() }
    }

    // MARK: OWNER shortcuts (every screen is checked again by the server: OWNER + 2FA)

    private var ownerShortcuts: some View {
        founderCard(title: "Gestion OWNER", rows: []) {
            NavigationLink(value: Route.security) {
                shortcut("lock.shield.fill", "Double authentification", twoFactor.isEmpty ? "Vérification…" : twoFactor)
            }
            NavigationLink(value: Route.ownerAdmin) {
                shortcut("crown.fill", "Centre administratif", "Utilisateurs, modération, sécurité, système")
            }
            NavigationLink { OwnerReferralOverviewView() } label: {
                shortcut("chart.bar.xaxis", "Parrainages des fondateurs", "Résultats de chaque fondateur")
            }
            NavigationLink { AdminInvitationsView() } label: {
                shortcut("envelope.open.fill", "Invitations fondateurs", "Créer, partager, révoquer · \(remaining) places")
            }
            NavigationLink { AdminCertificationsView() } label: {
                shortcut("checkmark.seal.fill", "Certifications", "Demandes et décisions")
            }
            NavigationLink { AdminEditorialProfilesView() } label: {
                shortcut("person.3.fill", "Profils officiels", "Les 13 identités et leurs statistiques")
            }
        }
    }

    private func shortcut(_ icon: String, _ title: String, _ subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Nova.founderGold).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Nova.founderGold.opacity(0.7))
        }
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }

    private func loadTwoFactor() async {
        guard roles.isOwner else { return }
        let factors = (try? await Supa.auth.mfa.listFactors())?.totp ?? []
        let verified = factors.contains { $0.status == .verified }
        let level = await session.assuranceLevel()
        twoFactor = !verified ? "Facultative — jamais exigée"
            : (level == "aal2" ? "Active · vérifiée pour cette session" : "Active · facultative")
    }

    private func founderCard(title: String, rows: [(String, String)], @ViewBuilder extra: () -> some View = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline).foregroundStyle(Nova.founderGold)
            ForEach(rows, id: \.0) { row in
                HStack {
                    Text(row.0).foregroundStyle(.white.opacity(0.75))
                    Spacer()
                    Text(row.1).font(.headline).foregroundStyle(.white)
                }
            }
            extra()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Nova.founderGold.opacity(0.3), lineWidth: 1))
    }

    private func benefit(_ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(Nova.founderGold)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Text(text).font(.subheadline).foregroundStyle(.white.opacity(0.65))
            }
        }
    }

    private var letterSheet: some View {
        ZStack {
            Nova.founderBg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "crown.fill").foregroundStyle(Nova.founderGold).font(.system(size: 26))
                    Text(FounderWelcome.letter)
                        .font(.system(size: 16)).foregroundStyle(.white.opacity(0.92)).lineSpacing(5)
                }
                .padding(24)
                .frame(maxWidth: 600, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .presentationDetents([.large])
    }
}
