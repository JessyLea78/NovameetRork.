import SwiftUI
import UIKit

/// Invitation entry point (opened from a /i/<code> link or the settings):
/// a 64-hex code claims founder status, anything else is a referral username.
struct InvitationSheet: View {
    let code: String
    @Environment(AppSession.self) private var session
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var roles = RoleCenter.shared
    @State private var text = ""
    @State private var busy = false
    @State private var notice = ""
    @State private var noticeIsError = false
    @State private var claimedNumber: Int?
    @State private var goFounderSpace = false

    var body: some View {
        NavigationStack {
            ZStack {
                NovaBackground(intensity: 0.5)
                ScrollView {
                    VStack(spacing: 18) {
                        Image(systemName: "envelope.fill").font(.system(size: 36)).foregroundStyle(Nova.gradient)
                        Text("Vous avez reçu une invitation")
                            .font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                        Text("Collez ici votre code d’invitation fondateur, ou le code de parrainage (@pseudo) d’un ami.")
                            .font(.subheadline).foregroundStyle(Nova.secondary).multilineTextAlignment(.center)
                        NovaField(icon: "key.fill", placeholder: "Code d’invitation ou @pseudo", text: $text)
                        HStack(spacing: 12) {
                            Button {
                                if let pasted = UIPasteboard.general.string, !pasted.isEmpty { text = pasted }
                            } label: {
                                Label("Coller", systemImage: "doc.on.clipboard")
                                    .frame(maxWidth: .infinity).frame(height: 50)
                            }
                            .buttonStyle(.bordered).tint(.white)
                            GradientButton(title: "Utiliser ce code", loading: busy,
                                           enabled: !text.trimmingCharacters(in: .whitespaces).isEmpty) {
                                Task { await submit() }
                            }
                        }
                        if !notice.isEmpty {
                            if noticeIsError { ErrorBanner(message: notice) } else { InfoBanner(message: notice) }
                        }
                        if claimedNumber != nil {
                            GradientButton(title: "Découvrir mon espace fondateur") {
                                dismiss()
                                router.push(.founderSpace)
                            }
                        }
                        Text("Les invitations fondateurs sont personnelles et à usage unique (100 places). Le parrainage est réservé aux nouveaux comptes.")
                            .font(.caption).foregroundStyle(Nova.secondary).multilineTextAlignment(.center)
                    }
                    .padding(22)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Invitation")
            .navigationBarTitleDisplayMode(.inline)
            .novaNavBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }.foregroundStyle(.white)
                }
            }
            .onAppear { if text.isEmpty { text = code } }
            .onChange(of: goFounderSpace) { _, go in
                if go { dismiss(); router.push(.founderSpace) }
            }
        }
    }

    private func submit() async {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        busy = true
        defer { busy = false }
        if NovaLinks.isShortCode(raw) || NovaLinks.isLongInviteToken(raw) {
            await claimFounder(NovaLinks.isShortCode(raw) ? raw.uppercased() : raw)
        } else {
            await registerReferral(raw)
        }
    }

    private func claimFounder(_ token: String) async {
        do {
            let result = try await FoundersAPI.claimFounder(token: token)
            guard result.ok != false else {
                notice = FoundersAPI.claimErrorMessage(reason: result.reason)
                noticeIsError = true
                Haptics.error()
                return
            }
            session.clearFounderInvite()
            await roles.refresh(accountId: session.accountId)
            let number = result.founder_number ?? roles.badge.founder_number
            claimedNumber = number
            // The backend inserts the durable in-app notification; preserve the existing local welcome.
            FounderWelcome.deliver(number: number)
            notice = "Invitation acceptée ! Vous faites désormais partie des 100 membres fondateurs de NovaMeet."
            noticeIsError = false
            Haptics.success()
        } catch {
            notice = FoundersAPI.claimErrorMessage(error)
            noticeIsError = true
            Haptics.error()
        }
    }

    private func registerReferral(_ raw: String) async {
        let username = raw.replacingOccurrences(of: "@", with: "").lowercased()
        do {
            let outcome = try await FoundersAPI.registerReferral(username: username)
            let msg = FoundersAPI.referralMessage(ok: outcome.ok, reason: outcome.reason)
            notice = msg.text
            noticeIsError = msg.isError
            if outcome.ok { Haptics.success() } else { Haptics.error() }
        } catch {
            notice = friendlyMessage(error)
            noticeIsError = true
            Haptics.error()
        }
    }
}
