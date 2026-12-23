import SwiftUI
import Supabase

/// Compact envelope card for the recipient's own profile. It never requests
/// another user's invitations; the RPC itself is scoped to auth.uid().
struct FounderEnvelopeCard: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var invitations: [FounderInvitationMessage] = []
    @State private var loading = true
    @State private var message: String?
    @State private var selected: FounderInvitationMessage?

    private var newest: FounderInvitationMessage? {
        invitations.first(where: { $0.statut == "en_attente" }) ?? invitations.first
    }

    var body: some View {
        Group {
            if loading {
                HStack(spacing: 10) {
                    ProgressView().tint(Nova.founderGold)
                    Text("Recherche de vos invitations…").font(.footnote).foregroundStyle(Nova.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .glass(20)
            } else if let invitation = newest {
                Button { selected = invitation } label: {
                    HStack(spacing: 14) {
                        Image(systemName: invitation.unread ? "envelope.badge.fill" : "envelope.open.fill")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(Nova.founderGold)
                            .frame(width: 44, height: 44)
                            .background(Nova.founderGold.opacity(0.12), in: Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(invitation.unread ? "Une invitation vous attend" : "Mes invitations fondateur")
                                .font(.subheadline.weight(.bold)).foregroundStyle(.white)
                            Text("\(invitation.sender_display_name ?? invitation.sender_username.map { "@\($0)" } ?? "NovaMeet") · \(invitation.statusLabel)")
                                .font(.caption).foregroundStyle(Nova.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 2)
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Nova.founderGold)
                    }
                    .padding(15)
                    .background(Nova.founderCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Nova.founderGold.opacity(0.4), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .sheet(item: $selected) { invitation in
                    FounderInvitationActionSheet(invitation: invitation) { Task { await load() } }
                }
            } else if let message {
                Text(message).font(.caption).foregroundStyle(Nova.secondary)
            }
        }
        .task(id: session.accountId) { await load() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await load() } } }
    }

    @MainActor
    private func load() async {
        guard session.accountId != nil else { invitations = []; loading = false; return }
        loading = true
        defer { loading = false }
        do {
            invitations = try await FoundersAPI.myFounderInvitations()
            message = nil
        } catch {
            invitations = []
            message = ServerFeature.isMissingServerObject(String(describing: error))
                ? ServerFeature.inviteUnavailableMessage
                : "Vos invitations sont momentanément indisponibles."
        }
    }
}

/// Full recipient inbox; refreshes from the server whenever opened or pulled to refresh.
struct MyFounderInvitationsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var invitations: [FounderInvitationMessage] = []
    @State private var loading = true
    @State private var error: String?
    @State private var selected: FounderInvitationMessage?

    var body: some View {
        ZStack {
            Nova.founderBg.ignoresSafeArea()
            Group {
                if loading && invitations.isEmpty {
                    ProgressView().tint(Nova.founderGold)
                } else if let error {
                    ErrorBanner(message: error).padding(20)
                } else if invitations.isEmpty {
                    EmptyState(icon: "envelope.badge", title: "Aucune invitation", message: "Les invitations fondateur adressées à ce compte apparaîtront ici.")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            ForEach(invitations) { invitation in
                                Button { selected = invitation } label: {
                                    VStack(alignment: .leading, spacing: 10) {
                                        FounderLetter(invitation: invitation)
                                            .frame(maxHeight: 250)
                                            .clipped()
                                        HStack {
                                            Text(invitation.statusLabel).font(.caption.weight(.bold)).foregroundStyle(invitation.statut == "en_attente" ? Nova.founderGold : Nova.secondary)
                                            Spacer()
                                            Text(invitation.created_at?.formatted(date: .abbreviated, time: .omitted) ?? "")
                                                .font(.caption2).foregroundStyle(Nova.secondary)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(18)
                        .frame(maxWidth: 640)
                        .frame(maxWidth: .infinity)
                    }
                    .refreshable { await load() }
                }
            }
        }
        .navigationTitle("Mes invitations")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task(id: session.accountId) { await load() }
        .task(id: session.accountId) { await listenForInvitationUpdates() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await load() } } }
        .sheet(item: $selected) { invitation in
            FounderInvitationActionSheet(invitation: invitation) { Task { await load() } }
        }
    }

    @MainActor
    private func load() async {
        guard session.accountId != nil else { invitations = []; loading = false; return }
        loading = true
        error = nil
        defer { loading = false }
        do { invitations = try await FoundersAPI.myFounderInvitations() }
        catch {
            if ServerFeature.isMissingServerObject(String(describing: error)) {
                invitations = []
                self.error = ServerFeature.inviteUnavailableMessage
            } else {
                self.error = friendlyMessage(error)
            }
        }
    }

    private func listenForInvitationUpdates() async {
        guard let uid = session.accountId else { return }
        let channel = Supa.base.channel("my-founder-invites-\(UUID().uuidString.prefix(8))")
        let inserts = channel.postgresChange(InsertAction.self, schema: "public", table: "notifications",
            filter: "user_id=eq.\(uid.uuidString.lowercased())")
        do { try await channel.subscribeWithError() } catch { return }
        for await _ in inserts { await load() }
        await channel.unsubscribe()
    }
}

private struct FounderInvitationActionSheet: View {
    let invitation: FounderInvitationMessage
    let onChanged: () -> Void
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var refusalReason = ""
    @State private var showRefusal = false
    @State private var status: String
    @State private var error: String?
    @State private var founderNumber: Int?

    init(invitation: FounderInvitationMessage, onChanged: @escaping () -> Void) {
        self.invitation = invitation
        self.onChanged = onChanged
        _status = State(initialValue: invitation.statut)
    }

    private var canRespond: Bool { status == "en_attente" }

    var body: some View {
        NavigationStack {
            ZStack {
                Nova.founderBg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        FounderLetter(invitation: invitation)
                        if let founderNumber {
                            InfoBanner(message: "Invitation acceptée. Vous êtes maintenant fondateur n°\(founderNumber).")
                        }
                        Text(statusLabel(status))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(status == "en_attente" ? Nova.founderGold : Nova.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let error { ErrorBanner(message: error) }
                        if canRespond {
                            GradientButton(title: "Accepter l’invitation", loading: busy) { Task { await accept() } }
                            Button("Refuser l’invitation", role: .destructive) { showRefusal = true }
                                .font(.subheadline.weight(.semibold))
                                .disabled(busy)
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Lettre fondateur")
            .navigationBarTitleDisplayMode(.inline)
            .novaNavBar()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() }.foregroundStyle(.white) } }
            .task { await markSeen() }
            .alert("Refuser cette invitation ?", isPresented: $showRefusal) {
                TextField("Motif (facultatif)", text: $refusalReason)
                Button("Refuser", role: .destructive) { Task { await refuse() } }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Le refus est définitif pour cette invitation.")
            }
        }
        .presentationDetents([.large])
    }

    @MainActor
    private func markSeen() async {
        guard invitation.viewed_at == nil else { return }
        try? await FoundersAPI.markFounderInvitationSeen(id: invitation.id)
        onChanged()
    }

    @MainActor
    private func accept() async {
        guard !busy, canRespond else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let result = try await FoundersAPI.acceptFounderInvitation(id: invitation.id)
            guard result.ok != false else {
                error = FoundersAPI.claimErrorMessage(reason: result.reason)
                return
            }
            status = "acceptee"
            founderNumber = result.founder_number
            await FoundersAPI.pushFounderInvitation(id: invitation.id)
            await RoleCenter.shared.refresh(accountId: session.accountId)
            Haptics.success()
            onChanged()
        } catch {
            self.error = FoundersAPI.claimErrorMessage(error)
            Haptics.error()
        }
    }

    @MainActor
    private func refuse() async {
        guard !busy, canRespond else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await FoundersAPI.refuseFounderInvitation(id: invitation.id, reason: refusalReason)
            status = "refusee"
            await FoundersAPI.pushFounderInvitation(id: invitation.id)
            Haptics.success()
            onChanged()
        } catch {
            self.error = FoundersAPI.claimErrorMessage(error)
            Haptics.error()
        }
    }

    private func statusLabel(_ value: String) -> String {
        switch value {
        case "en_attente": "En attente de votre réponse"
        case "acceptee": "Invitation acceptée"
        case "refusee": "Invitation refusée"
        case "annulee": "Invitation annulée par l’OWNER"
        case "expiree": "Invitation expirée"
        default: "Statut indisponible"
        }
    }
}

private extension FounderInvitationMessage {
    var statusLabel: String {
        switch statut {
        case "en_attente": "En attente"
        case "acceptee": "Acceptée"
        case "refusee": "Refusée"
        case "annulee": "Annulée"
        case "expiree": "Expirée"
        default: "Invitation"
        }
    }
}
