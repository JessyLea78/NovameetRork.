import SwiftUI
import Supabase

/// Certification of an account. Adults only (18+). Document intake is gated by
/// the server-side `certification_intake` feature flag (migration 16, off):
/// while it is off, NO upload UI is shown and nothing is simulated.
struct CertificationView: View {
    @Environment(AppSession.self) private var session
    @State private var roles = RoleCenter.shared
    @State private var loading = true
    @State private var twoFactorOn = false
    @State private var intakeOn = false
    @State private var requests: [CertRequest] = []
    @State private var loadError: String?
    @State private var adult = false
    @State private var sending = false
    @State private var info: String?

    nonisolated struct CertRequest: Decodable, Identifiable, Sendable {
        let id: UUID
        let status: String
        let created_at: String?
    }

    private var emailOK: Bool { session.emailConfirmed }

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    requirements
                    intakeSection
                    requestsSection
                }
                .padding(16)
                .padding(.bottom, 40)
            }
        }
        .navigationTitle("Certification")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { await load() }
        .refreshable { await load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 34)).foregroundStyle(Nova.blue)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Certifier mon compte").font(.title3.bold()).foregroundStyle(.white)
                    Text("Réservé aux personnes majeures (18 ans et plus).").font(.subheadline).foregroundStyle(Nova.secondary)
                }
            }
            Text("La certification permet de prouver son identité à NovaMeet. Elle est distincte du badge des profils officiels et éditoriaux, réservé aux comptes gérés par l'équipe NovaMeet.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            Text("Protection des mineurs : NovaMeet accepte les inscriptions dès 16 ans, mais la certification est interdite aux moins de 18 ans. Aucun document d'identité n'est demandé aux mineurs.")
                .font(.footnote).foregroundStyle(Nova.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .background(Nova.amber.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).glass(18)
    }

    private var requirements: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Conditions préalables").font(.headline).foregroundStyle(.white)
            requirementRow(done: emailOK, title: "E-mail confirmé",
                           detail: session.email ?? "Adresse e-mail du compte")
            if !emailOK {
                NavigationLink(value: Route.security) {
                    Text("Confirmer mon e-mail dans Sécurité").foregroundStyle(Nova.cyan)
                }
            }
            requirementRow(done: twoFactorOn, title: "Vérification en deux étapes (2FA) activée",
                           detail: "Une application d'authentification (aucun SMS).")
            if !twoFactorOn {
                NavigationLink(value: Route.security) {
                    Text("Activer la 2FA dans Sécurité").foregroundStyle(Nova.cyan)
                }
            }
            Text("Ces conditions sont vérifiées sur le serveur au moment de l'envoi d'une demande. La certification exigera en outre une confirmation d'âge (18 ans et plus) et une pièce d'identité, examinées manuellement.")
                .font(.caption).foregroundStyle(Nova.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).glass(18)
    }

    private func requirementRow(done: Bool, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(done ? Nova.mint : Nova.amber)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.white)
                Text(detail).font(.caption).foregroundStyle(Nova.secondary)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var intakeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Envoi de documents").font(.headline).foregroundStyle(.white)
            if loading {
                HStack { ProgressView().tint(.white); Text("Vérification…").foregroundStyle(Nova.secondary) }
            } else if intakeOn {
                // Demande sans document : la pièce d'identité n'est jamais collectée ici.
                // L'équipe examine la demande manuellement ; aucun document n'est envoyé ni simulé.
                Toggle(isOn: $adult) {
                    Text("Je confirme avoir 18 ans ou plus.").foregroundStyle(.white)
                }
                .tint(Nova.blue)
                if let info { InfoBanner(message: info) }
                Button {
                    Task { await submit() }
                } label: {
                    HStack { if sending { ProgressView().tint(.white) }; Text("Envoyer ma demande").font(.headline) }
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(Nova.gradient, in: Capsule()).foregroundStyle(.white)
                }
                .buttonStyle(PressableStyle())
                .disabled(!adult || !emailOK || !twoFactorOn || sending || requests.contains { $0.status == "pending" })
                Text("Aucune pièce d'identité n'est collectée par cette version : l'examen est manuel et sécurisé par l'équipe. Vos données de demande peuvent être supprimées à tout moment une fois la demande refusée.")
                    .font(.caption).foregroundStyle(Nova.secondary)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock.fill").foregroundStyle(Nova.amber)
                    Text("La collecte de documents est désactivée tant que la sécurité et la conformité RGPD ne sont pas validées.")
                        .font(.subheadline).foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).glass(18)
    }

    @ViewBuilder
    private var requestsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mes demandes").font(.headline).foregroundStyle(.white)
            if let loadError {
                ErrorBanner(message: loadError)
            } else if loading {
                HStack { ProgressView().tint(.white); Text("Chargement…").foregroundStyle(Nova.secondary) }
            } else if requests.isEmpty {
                Text("Aucune demande pour le moment.").font(.subheadline).foregroundStyle(Nova.secondary)
            } else {
                if requests.contains(where: { $0.status == "rejected" }) {
                    Button("Supprimer mes demandes refusées") { Task { await purge() } }
                        .font(.footnote).foregroundStyle(Nova.cyan)
                }
                ForEach(requests) { r in
                    HStack(spacing: 12) {
                        Image(systemName: icon(for: r.status)).foregroundStyle(color(for: r.status))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label(for: r.status)).foregroundStyle(.white)
                            if let d = r.created_at, d.count >= 10 {
                                Text("Envoyée le \(String(d.prefix(10)))").font(.caption).foregroundStyle(Nova.secondary)
                            }
                        }
                        Spacer()
                        if r.status == "pending" {
                            Button("Annuler") { Task { await cancel(r.id) } }.foregroundStyle(Nova.cyan)
                        }
                    }
                    .padding(12)
                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .leading)
        .padding(16).glass(18)
    }

    private func icon(for status: String) -> String {
        switch status {
        case "approved": "checkmark.seal.fill"
        case "rejected": "xmark.seal.fill"
        default: "clock.fill"
        }
    }

    private func color(for status: String) -> Color {
        switch status {
        case "approved": Nova.mint
        case "rejected": Nova.danger
        default: Nova.amber
        }
    }

    private func label(for status: String) -> String {
        switch status {
        case "approved": "Demande approuvée"
        case "rejected": "Demande refusée"
        default: "Demande en cours d'examen"
        }
    }

    private func submit() async {
        sending = true; defer { sending = false }
        do {
            _ = try await API.db.rpc("request_certification", params: ["p_adult": true]).execute()
            info = "Demande envoyée. Vous serez notifié de la décision."
            adult = false
            await load()
        } catch {
            let m = "\(error)"
            info = m.contains("mfa_required") ? "Validez votre code à usage unique (2FA activée sur votre compte) puis réessayez."
                : m.contains("request_already_pending") ? "Une demande est déjà en cours."
                : m.contains("too_many_requests") ? "Trop de demandes récentes, réessayez plus tard."
                : m.contains("already_verified") ? "Votre compte est déjà certifié."
                : m.contains("certification_not_enabled") ? "Les demandes ne sont pas encore ouvertes."
                : "Impossible d'envoyer la demande pour le moment."
        }
    }

    private func cancel(_ id: UUID) async {
        _ = try? await API.db.rpc("cancel_certification_request", params: ["p_id": id.uuidString]).execute()
        await load()
    }

    private func purge() async {
        _ = try? await API.db.rpc("delete_my_rejected_certifications").execute()
        await load()
    }

    private func load() async {
        loading = true
        loadError = nil
        await roles.refresh(accountId: session.accountId)
        intakeOn = roles.flag("certification_intake")

        if let user = try? await Supa.auth.user() {
            session.emailConfirmed = user.emailConfirmedAt != nil
        }
        if let factors = try? await Supa.auth.mfa.listFactors() {
            twoFactorOn = factors.all.contains { $0.factorType == "totp" && $0.status == .verified }
        }

        // Own requests only (RLS: user_id = auth.uid()).
        if let accountId = session.accountId {
            do {
                requests = try await API.db.from("certification_requests")
                    .select("id,status,created_at")
                    .eq("user_id", value: accountId.uuidString)
                    .order("created_at", ascending: false)
                    .execute().value
            } catch {
                requests = []
                loadError = "Impossible de lire vos demandes de certification. Réessayez dans un instant."
            }
        }
        loading = false
    }
}
