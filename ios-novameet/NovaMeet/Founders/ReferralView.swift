import SwiftUI

/// Defensive gate for the legacy settings route. The personal referral screen is
/// available only to accounts the server has already assigned the founder role.
struct ReferralView: View {
    @Environment(AppSession.self) private var session
    @State private var roles = RoleCenter.shared

    var body: some View {
        Group {
            if roles.hasFounderReferral {
                FounderReferralBoardView()
            } else {
                EmptyState(
                    icon: "lock.shield.fill",
                    title: "Réservé aux fondateurs",
                    message: "Seul un compte auquel le OWNER a attribué le statut de fondateur peut parrainer des personnes."
                )
            }
        }
        .task(id: session.accountId) {
            await roles.refresh(accountId: session.accountId)
        }
    }
}
