import SwiftUI

/// Shared building blocks for the OWNER admin center: MFA refusal banner,
/// explicit loading / empty / error states, and the centered list style.

/// Shown whenever the server refuses a call for a missing 2FA step
/// (aal2 / mfa_required / forbidden). Links to the real Security screen.
struct AdminMFABanner: View {
    @Environment(Router.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(Nova.amber)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Vérification en deux étapes requise")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Text("Le serveur refuse cette action : la base de production exige encore une session vérifiée en deux étapes pour les opérations OWNER (règle posée par la migration 16, retirée par la migration 45 — non appliquée). L'application, elle, n'impose aucune 2FA, et Face ID ne peut pas remplacer cette vérification côté serveur. Deux issues : activer la 2FA ci-dessous (déblocage immédiat), ou faire appliquer la migration 45 pour que la 2FA redevienne facultative.")
                        .font(.subheadline)
                        .foregroundStyle(Nova.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            Button {
                Haptics.tap()
                router.push(.security)
            } label: {
                Label("Activer la 2FA maintenant", systemImage: "key.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Nova.cyan)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(Nova.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Nova.amber.opacity(0.45), lineWidth: 1))
    }
}

/// Error section used by every admin screen: the 2FA banner when the server
/// asked for it, otherwise the real server message (in French) + retry.
struct AdminErrorSection: View {
    let error: Error
    var onRetry: (() -> Void)? = nil

    var body: some View {
        if AdminAPI.isMFAError(error) {
            AdminMFABanner()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ErrorBanner(message: friendlyMessage(error))
                if let onRetry {
                    Button("Réessayer", action: onRetry)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Nova.cyan)
                }
            }
        }
    }
}

/// One-line status chip (invitation active, certification pending…).
struct AdminStatusChip: View {
    let text: String
    var tint: Color = Nova.cyan

    var body: some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(tint.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.4), lineWidth: 1))
    }
}

/// Centered, max-width list on the NovaMeet night background (iPad-friendly).
struct AdminListStyle: ViewModifier {
    func body(content: Content) -> some View {
        ZStack {
            NovaBackground(intensity: 0.5)
            content
                .scrollContentBackground(.hidden)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
        }
        .tint(Nova.cyan)
    }
}

extension View {
    func adminListStyle() -> some View { modifier(AdminListStyle()) }

    /// Standard admin row background: #101528 surface, soft continuous corners.
    func adminRow() -> some View {
        listRowBackground(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Nova.surface.opacity(0.85))
                .padding(.vertical, 4)
        )
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
    }
}

/// Big number tile for the overview and cumulative editorial stats.
struct AdminStatTile: View {
    let title: String
    let value: String
    var icon: String = "chart.bar.fill"
    var tint: Color = Nova.cyan
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.caption.weight(.bold)).foregroundStyle(tint)
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(Nova.secondary).lineLimit(1)
            }
            Text(value).font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
            if let detail {
                Text(detail).font(.caption2).foregroundStyle(Nova.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glass(18)
    }
}
