import SwiftUI
import UIKit
import CoreImage
import Supabase

/// Screen 4 — founder invitations. `create_founder_invitation` returns the
/// raw token ONCE: it is shown here with its link, a QR code and a share
/// button, then only its status remains (`owner_founder_invitations`).
struct AdminInvitationsView: View {
    @Environment(ToastCenter.self) private var toast
    @State private var invitations: [FounderInvitationRow] = []
    @State private var loading = true
    @State private var error: Error?
    @State private var note = ""
    @State private var creating = false
    @State private var createdToken: String?
    @State private var createdShare: FounderShareResult?
    @State private var revokingId: UUID?
    @State private var pendingRevoke: FounderInvitationRow?

    private var createdURL: URL? {
        createdToken.map { NovaLinks.invite($0) }
    }
    private var createdShareURL: URL? {
        createdShare.map { NovaLinks.invite($0.code) }
    }

    var body: some View {
        List {
            AdminInviteTargetSection { Task { await load() } }
            if let error {
                Section { AdminErrorSection(error: error) { Task { await load() } } }
                    .adminRow()
            } else if loading && invitations.isEmpty {
                Section {
                    HStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Chargement des invitations…").foregroundStyle(Nova.secondary)
                    }
                }
                .adminRow()
            } else {
                if let share = createdShare, let url = createdShareURL {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Code fondateur prêt à partager", systemImage: "qrcode")
                                .font(.subheadline.weight(.bold)).foregroundStyle(Nova.founderGold)
                            Text("Code à 8 caractères. Le jeton long reste également valide pour compatibilité.")
                                .font(.footnote).foregroundStyle(Nova.secondary)
                            if let qr = Self.qrImage(for: url.absoluteString) {
                                Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
                                    .frame(width: 180, height: 180).padding(10)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                                    .frame(maxWidth: .infinity)
                            }
                            Text(share.code).font(.system(size: 26, weight: .bold, design: .monospaced))
                                .tracking(4).foregroundStyle(Nova.founderGold).textSelection(.enabled)
                            Text(url.absoluteString).font(.caption.monospaced()).foregroundStyle(Nova.cyan)
                                .textSelection(.enabled).lineLimit(2)
                            HStack(spacing: 12) {
                                ShareLink(item: url) { Label("Partager le QR / lien", systemImage: "square.and.arrow.up").foregroundStyle(.white) }
                                Button("Copier le code") { UIPasteboard.general.string = share.code; toast.show("Code fondateur copié.") }
                                    .foregroundStyle(Nova.cyan)
                            }
                            Text("Jeton long de compatibilité : \(share.token)")
                                .font(.caption2.monospaced()).foregroundStyle(Nova.secondary).textSelection(.enabled).lineLimit(2)
                        }
                        .padding(.vertical, 4)
                    } header: { Text("Invitation partageable") }
                    .adminRow()
                }

                if let token = createdToken, let url = createdURL {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                Image(systemName: "key.fill").foregroundStyle(Nova.amber)
                                Text("Invitation créée — à partager maintenant")
                                    .font(.subheadline.weight(.bold)).foregroundStyle(.white)
                            }
                            Text("Ce jeton ne sera plus jamais affiché. Copiez le lien ou partagez-le avant de quitter cet écran.")
                                .font(.footnote).foregroundStyle(Nova.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if let qr = Self.qrImage(for: url.absoluteString) {
                                Image(uiImage: qr)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 190, height: 190)
                                    .padding(12)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .frame(maxWidth: .infinity)
                            }
                            Text(url.absoluteString)
                                .font(.footnote.monospaced())
                                .foregroundStyle(Nova.cyan)
                                .textSelection(.enabled)
                                .lineLimit(3)
                            Text(token)
                                .font(.caption2.monospaced())
                                .foregroundStyle(Nova.secondary)
                                .textSelection(.enabled)
                                .lineLimit(2)
                            HStack(spacing: 10) {
                                ShareLink(item: url) {
                                    Label("Partager le lien", systemImage: "square.and.arrow.up")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 14).padding(.vertical, 9)
                                        .background(Nova.gradient, in: Capsule())
                                }
                                Button {
                                    UIPasteboard.general.string = url.absoluteString
                                    toast.show("Lien d'invitation copié.")
                                } label: {
                                    Label("Copier", systemImage: "doc.on.doc")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(Nova.cyan)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text("Nouvelle invitation")
                    }
                    .adminRow()
                }

                Section {
                    TextField("Note optionnelle (visible seulement ici)", text: $note)
                        .foregroundStyle(.white)
                    Button {
                        Task { await create() }
                    } label: {
                        HStack {
                            Text("Créer une invitation fondateur").foregroundStyle(.white).font(.subheadline.weight(.bold))
                            Spacer()
                            if creating { ProgressView().tint(.white) }
                        }
                    }
                    .disabled(creating)
                    .listRowBackground(Nova.gradient.opacity(0.9))
                    Button {
                        Task { await createShare() }
                    } label: {
                        HStack {
                            Text("Créer un code court + QR").foregroundStyle(Nova.founderGold).font(.subheadline.weight(.bold))
                            Spacer()
                            if creating { ProgressView().tint(Nova.founderGold) }
                        }
                    }
                    .disabled(creating)
                } header: {
                    Text("Créer une invitation")
                } footer: {
                    Text("Le destinataire ouvre le lien et réclame son numéro de fondateur. Une invitation révoquée ou expirée ne fonctionne plus.")
                }

                if invitations.isEmpty {
                    Section {
                        EmptyState(icon: "envelope.slash", title: "Aucune invitation",
                                   message: "Aucune invitation fondateur n'a encore été créée. Créez-en une ci-dessus pour inviter un membre.")
                    }
                    .adminRow()
                } else {
                    Section("Toutes les invitations") {
                        ForEach(invitations) { invitation in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Text(invitation.note?.isEmpty == false ? invitation.note! : "Invitation fondateur")
                                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                                    Spacer()
                                    AdminStatusChip(
                                        text: invitation.statusText,
                                        tint: invitation.isActive ? Nova.mint : (["Utilisée", "Acceptée"].contains(invitation.statusText) ? Nova.cyan : Nova.danger))
                                }
                                Text("Créée le \(AdminDates.dateTime(invitation.created_at)) · Expire le \(AdminDates.day(invitation.expires_at))")
                                    .font(.caption).foregroundStyle(Nova.secondary)
                                if let username = invitation.invited_username {
                                    Text("Destinataire : @\(username)").font(.caption).foregroundStyle(Nova.secondary)
                                }
                                if let shortCode = invitation.short_code {
                                    Text("Code : \(shortCode)").font(.caption.monospaced()).foregroundStyle(Nova.founderGold)
                                }
                                if let refusedAt = invitation.refused_at {
                                    Text("Refusée le \(AdminDates.dateTime(refusedAt))").font(.caption).foregroundStyle(Nova.secondary)
                                }
                                if let usedAt = invitation.used_at {
                                    Text("Utilisée le \(AdminDates.dateTime(usedAt))")
                                        .font(.caption).foregroundStyle(Nova.secondary)
                                }
                                if let revokedAt = invitation.revoked_at {
                                    Text("Révoquée le \(AdminDates.dateTime(revokedAt))")
                                        .font(.caption).foregroundStyle(Nova.secondary)
                                }
                                if invitation.isActive {
                                    Button(role: .destructive) {
                                        pendingRevoke = invitation
                                    } label: {
                                        HStack {
                                            Label("Révoquer cette invitation", systemImage: "slash.circle.fill")
                                            Spacer()
                                            if revokingId == invitation.id { ProgressView().tint(.white) }
                                        }
                                    }
                                    .disabled(revokingId != nil)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .adminRow()
                    }
                }
            }
        }
        .adminListStyle()
        .navigationTitle("Invitations fondateurs")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .refreshable { await load() }
        .task { await load() }
        .task { await listenForInvitationUpdates() }
        .alert("Révoquer cette invitation ?", isPresented: Binding(
            get: { pendingRevoke != nil },
            set: { if !$0 { pendingRevoke = nil } }
        )) {
            Button("Annuler", role: .cancel) { pendingRevoke = nil }
            Button("Révoquer", role: .destructive) {
                if let invitation = pendingRevoke {
                    pendingRevoke = nil
                    Task { await revoke(invitation) }
                }
            }
        } message: {
            Text("Le lien correspondant cessera immédiatement de fonctionner.")
        }
    }

    private func load() async {
        loading = true
        error = nil
        do {
            invitations = try await AdminAPI.invitations()
        } catch {
            self.error = error
            if AdminAPI.isMFAError(error) { invitations = [] }
        }
        loading = false
    }

    private func listenForInvitationUpdates() async {
        guard let uid = Supa.base.auth.currentUser?.id else { return }
        let channel = Supa.base.channel("owner-founder-invites-\(UUID().uuidString.prefix(8))")
        let inserts = channel.postgresChange(InsertAction.self, schema: "public", table: "notifications",
            filter: "user_id=eq.\(uid.uuidString.lowercased())")
        do { try await channel.subscribeWithError() } catch { return }
        for await _ in inserts { await load() }
        await channel.unsubscribe()
    }

    private func create() async {
        creating = true
        defer { creating = false }
        do {
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            createdToken = try await AdminAPI.createInvitation(note: trimmed.isEmpty ? nil : trimmed)
            createdShare = nil
            note = ""
            toast.show("Invitation créée. Partagez-la maintenant.")
            await load()
        } catch {
            toast.show(AdminAPI.isMFAError(error) ? "Vérification en deux étapes requise pour créer une invitation." : friendlyMessage(error), error: true)
        }
    }

    private func createShare() async {
        creating = true
        defer { creating = false }
        do {
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            createdShare = try await AdminAPI.createInvitationShare(note: trimmed.isEmpty ? nil : trimmed)
            createdToken = nil
            note = ""
            toast.show("Code fondateur créé. Partagez-le maintenant.")
            await load()
        } catch {
            toast.show(AdminAPI.isMFAError(error) ? "Vérification en deux étapes requise pour créer une invitation." : friendlyMessage(error), error: true)
        }
    }

    private func revoke(_ invitation: FounderInvitationRow) async {
        revokingId = invitation.id
        defer { revokingId = nil }
        do {
            try await AdminAPI.revokeInvitation(invitation.id)
            if createdToken != nil, !invitation.isActive { /* expirée déjà gérée par le statut */ }
            toast.show("Invitation révoquée.")
            await load()
        } catch {
            toast.show(AdminAPI.isMFAError(error) ? "Vérification en deux étapes requise pour révoquer une invitation." : friendlyMessage(error), error: true)
        }
    }

    /// QR code generated on-device with CoreImage (no network, no cost).
    nonisolated static func qrImage(for text: String) -> UIImage? {
        guard let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        let context = CIContext()
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
