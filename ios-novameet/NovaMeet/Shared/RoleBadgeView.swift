import SwiftUI

/// Clickable role badge of a user.
///
/// The role always comes from the server (`RoleCenter.shared.badge(of:)` /
/// `badge_of` RPC): OWNER and founder badges are never computed on the device.
/// `verified` is the profile's `is_verified` flag as read by the caller.
///
/// Certification: `admin_review_certification` (OWNER only since migration 45) sets `profiles.is_verified`
/// on approval and clears it on revocation; nothing is granted automatically. Intake of
/// requests stays behind the `certification_intake` flag (off).
/// Gold crown (+ star for OWNER only) shown just above a profile photo.
struct ProfileCrownView: View {
    let userId: UUID
    @State private var badge: RoleBadge?
    var body: some View {
        Group {
            if let badge, badge.isFounder {
                HStack(spacing: 4) {
                    Image(systemName: "crown.fill")
                    if badge.isOwner { Image(systemName: "star.fill") }
                }
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Nova.founderGold)
                .shadow(color: .black.opacity(0.5), radius: 3)
                .accessibilityLabel(badge.isOwner ? "Couronne et étoile OWNER" : "Couronne fondateur")
            }
        }
        .task(id: userId) { badge = await RoleCenter.shared.badge(of: userId) }
    }
}

struct RoleBadgeView: View {
    let userId: UUID
    var verified: Bool = false
    var size: CGFloat = 18

    @State private var badge: RoleBadge?
    @State private var showInfo = false

    enum Kind: Equatable {
        case owner
        case founder(Int)
        case official

        var title: String {
            switch self {
            case .owner: "Compte OWNER"
            case .founder(let n): "Membre fondateur N° \(String(format: "%03d", n))"
            case .official: "Compte officiel NovaMeet"
            }
        }

        var meaning: String {
            switch self {
            case .owner:
                "Ce badge désigne le compte du fondateur et propriétaire de NovaMeet. La couronne et l'étoile dorée exclusive accompagnent le sceau bleu de vérification."
            case .founder:
                "Ce badge désigne l'un des membres fondateurs de NovaMeet. Le numéro doré est celui attribué à ce compte parmi les fondateurs."
            case .official:
                "Ce badge désigne un profil officiel ou éditorial géré par l'équipe NovaMeet. Il ne s'agit pas d'une certification d'identité."
            }
        }

        var how: String {
            switch self {
            case .owner, .founder:
                "Ce statut est attribué côté serveur par NovaMeet. Il ne peut ni être acheté, ni être demandé depuis l'application."
            case .official:
                "Ce badge est accordé uniquement aux profils officiels et éditoriaux de NovaMeet. La certification des comptes n'est pas encore ouverte : aucun membre ne peut pour l'instant obtenir un badge de certification."
            }
        }
    }

    private var kind: Kind? {
        if let badge, badge.isOwner { return .owner }
        if let badge, let n = badge.founder_number { return .founder(n) }
        if verified { return .official }
        return nil
    }

    var body: some View {
        Group {
            if let kind {
                Button {
                    Haptics.tap()
                    showInfo = true
                } label: {
                    content(kind)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(kind.title)
                .accessibilityHint("Touchez pour plus d'informations sur ce badge")
                .sheet(isPresented: $showInfo) {
                    BadgeInfoSheet(kind: kind)
                }
            }
        }
        .task(id: userId) {
            badge = await RoleCenter.shared.badge(of: userId)
        }
    }

    @ViewBuilder
    private func content(_ kind: Kind) -> some View {
        switch kind {
        case .owner:
            // Blue certification seal right after the name; the crown and the
            // star sit above the profile photo (see ProfileCrownView).
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: size))
                .foregroundStyle(Nova.blue)
        case .founder(let n):
            Text("N° \(String(format: "%03d", n))")
                .font(.system(size: size * 0.55, weight: .bold))
                .foregroundStyle(Nova.founderBg)
                .padding(.horizontal, size * 0.45)
                .padding(.vertical, size * 0.22)
                .background(Nova.founderGold, in: Capsule())
        case .official:
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: size))
                .foregroundStyle(Nova.blue)
        }
    }
}

private struct BadgeInfoSheet: View {
    let kind: RoleBadgeView.Kind

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.6)
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(tint)
                    Text(kind.title)
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                }
                Text(kind.meaning)
                    .foregroundStyle(.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Comment ce badge est-il obtenu ?")
                        .font(.subheadline.bold())
                        .foregroundStyle(Nova.secondary)
                    Text(kind.how)
                        .foregroundStyle(.white.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .presentationDetents([.medium])
        .presentationBackground(Nova.bg)
    }

    private var icon: String {
        switch kind {
        case .owner: "crown.fill"
        case .founder: "seal.fill"
        case .official: "checkmark.seal.fill"
        }
    }

    private var tint: Color {
        switch kind {
        case .owner, .founder: Nova.founderGold
        case .official: Nova.blue
        }
    }
}
