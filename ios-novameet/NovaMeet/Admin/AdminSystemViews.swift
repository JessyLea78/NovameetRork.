import SwiftUI
import PostgREST
import Supabase

/// Remaining OWNER admin screens: certifications, reports, editorial profiles,
/// feature flags, sessions, audit log and the publishing calendar.
/// Every call goes through OWNER-only RPCs (migration 45); refusals show an error banner.

/// Generic load / error / empty wrapper shared by the screens below.
struct AdminLoadedList<Item, Rows: View>: View {
    let title: String
    let emptyIcon: String
    let emptyTitle: String
    let emptyMessage: String
    let load: () async throws -> [Item]
    @ViewBuilder let rows: ([Item], @escaping () async -> Void) -> Rows

    @State private var items: [Item] = []
    @State private var loading = true
    @State private var error: Error?

    var body: some View {
        List {
            if let error {
                Section { AdminErrorSection(error: error) { Task { await reload() } } }.adminRow()
            } else if loading {
                Section { ProgressView().tint(.white).frame(maxWidth: .infinity) }.adminRow()
            } else if items.isEmpty {
                Section { EmptyState(icon: emptyIcon, title: emptyTitle, message: emptyMessage) }.adminRow()
            } else {
                rows(items, reload)
            }
        }
        .adminListStyle()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .refreshable { await reload() }
        .task { await reload() }
    }

    private func reload() async {
        do {
            items = try await load()
            error = nil
        } catch {
            self.error = error
        }
        loading = false
    }
}

// MARK: Certifications

struct AdminCertificationsView: View {
    @Environment(ToastCenter.self) private var toast

    var body: some View {
        AdminLoadedList(title: "Certifications", emptyIcon: "checkmark.seal",
                        emptyTitle: "Aucune demande",
                        emptyMessage: "La réception des demandes est désactivée tant qu’une vérification d’âge sécurisée et gratuite n’est pas disponible.",
                        load: AdminAPI.certifications) { items, reload in
            Section {
                ForEach(items) { r in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("@\(r.username ?? "—")").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Spacer()
                            AdminStatusChip(text: r.status, tint: r.status == "approved" ? Nova.mint : (r.status == "rejected" ? Nova.pink : Nova.amber))
                        }
                        Text("Majorité déclarée : \(r.adult_confirmed == true ? "oui" : "non") · Reçue le \(AdminDates.day(r.created_at))")
                            .font(.caption).foregroundStyle(Nova.secondary)
                        if r.status == "pending" {
                            HStack {
                                Button("Refuser") { review(r, "reject", reload) }.foregroundStyle(Nova.pink)
                                Spacer()
                                Button("Approuver") { review(r, "approve", reload) }.foregroundStyle(Nova.mint)
                            }
                            .buttonStyle(.borderless).font(.subheadline.weight(.bold))
                        } else if r.status == "approved" {
                            Button("Révoquer la certification") { review(r, "revoke", reload) }
                                .buttonStyle(.borderless).font(.subheadline.weight(.bold)).foregroundStyle(Nova.pink)
                        }
                    }
                    .adminRow()
                }
            } footer: {
                Text("Certification réservée aux majeurs. Aucune certification n’est accordée automatiquement.")
            }
        }
    }

    private func review(_ r: AdminCertRequest, _ action: String, _ reload: @escaping () async -> Void) {
        Task {
            do { try await AdminAPI.reviewCertification(r.id, action: action); await reload() }
            catch { toast.error(error) }
        }
    }
}

// MARK: Signalements

struct AdminReportsView: View {
    var body: some View {
        AdminLoadedList(title: "Signalements", emptyIcon: "flag.slash",
                        emptyTitle: "Aucun signalement", emptyMessage: "Les signalements des utilisateurs apparaîtront ici.",
                        load: { try await AdminAPI.recentReports(limit: 100) }) { items, _ in
            Section {
                ForEach(items) { r in
                    Group {
                        if let target = r.target_user_id {
                            NavigationLink(value: Route.profile(target)) { reportRow(r) }
                        } else {
                            reportRow(r)
                        }
                    }
                    .adminRow()
                }
            }
        }
    }

    private func reportRow(_ r: AdminReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(r.reason?.isEmpty == false ? r.reason! : "Signalement").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            Text("Cible : @\(r.target_username ?? "—") · \(r.target_post_id != nil ? "publication" : (r.target_comment_id != nil ? "commentaire" : "compte"))")
                .font(.caption).foregroundStyle(Nova.secondary)
            Text("Par @\(r.reporter_username ?? "—") · \(AdminDates.dateTime(r.created_at))")
                .font(.caption2).foregroundStyle(Nova.secondary)
        }
    }
}

// MARK: Profils éditoriaux

nonisolated struct EditorialProfileRow: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let username: String
    let display_name: String?
    let avatar_url: String?
}

struct AdminEditorialProfilesView: View {
    static let usernames = ["novameet", "novameet.official", "nova.funny", "nova.beauty", "nova.fashion", "nova.gaming",
                            "nova.food", "nova.animals", "nova.buzz", "nova.sport", "nova.travel", "nova.music", "nova.world"]

    var body: some View {
        AdminLoadedList(title: "Profils officiels", emptyIcon: "person.3",
                        emptyTitle: "Aucun profil", emptyMessage: "Les profils officiels n’ont pas pu être chargés.",
                        load: load) { items, _ in
            Section {
                ForEach(items) { p in
                    NavigationLink(value: Route.profileStats(p.id)) {
                        HStack(spacing: 12) {
                            Avatar(url: p.avatar_url.flatMap(URL.init(string:)), name: p.display_name ?? p.username, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.display_name ?? p.username).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                Text("@\(p.username)").font(.caption).foregroundStyle(Nova.secondary)
                            }
                        }
                    }
                    .adminRow()
                }
            } footer: {
                Text("Statistiques réelles de chaque profil. Pour publier en leur nom : Profil → sélecteur d’identité.")
            }
        }
    }

    private func load() async throws -> [EditorialProfileRow] {
        let rows: [EditorialProfileRow] = try await Supa.base.from("profiles")
            .select("id,username,display_name,avatar_url")
            .in("username", values: Self.usernames).execute().value
        return rows.sorted { (Self.usernames.firstIndex(of: $0.username) ?? 99) < (Self.usernames.firstIndex(of: $1.username) ?? 99) }
    }
}

// MARK: Fonctionnalités

struct AdminFlagsView: View {
    @Environment(ToastCenter.self) private var toast

    var body: some View {
        AdminLoadedList(title: "Fonctionnalités", emptyIcon: "switch.2",
                        emptyTitle: "Aucun interrupteur", emptyMessage: "Aucune fonctionnalité pilotable.",
                        load: AdminAPI.flags) { items, reload in
            Section {
                ForEach(items, id: \.key) { f in
                    Toggle(isOn: Binding(get: { f.enabled }, set: { v in set(f.key, v, reload) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.key).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            if let note = f.note, !note.isEmpty {
                                Text(note).font(.caption).foregroundStyle(Nova.secondary)
                            }
                        }
                    }
                    .tint(Nova.cyan)
                    .adminRow()
                }
            } footer: {
                Text("Les fonctions sensibles (rémunération, Coins, certification, LIVE public) restent désactivées tant qu’elles ne sont pas sécurisées.")
            }
        }
    }

    private func set(_ key: String, _ value: Bool, _ reload: @escaping () async -> Void) {
        Task {
            do { try await AdminAPI.setFlag(key, enabled: value); await reload() }
            catch { toast.error(error) }
        }
    }
}

// MARK: Sécurité (sessions + journal)

struct AdminSessionsView: View {
    @Environment(ToastCenter.self) private var toast

    var body: some View {
        AdminLoadedList(title: "Sessions actives", emptyIcon: "iphone.slash",
                        emptyTitle: "Aucune session", emptyMessage: "Aucune session active.",
                        load: AdminAPI.sessions) { items, reload in
            Section {
                ForEach(items) { s in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.user_agent ?? "Appareil inconnu").font(.subheadline).foregroundStyle(.white).lineLimit(2)
                        Text("\(s.aal == "aal2" ? "2FA vérifiée" : "Sans 2FA") · \(AdminDates.dateTime(s.updated_at ?? s.created_at))")
                            .font(.caption).foregroundStyle(Nova.secondary)
                        Button("Révoquer", role: .destructive) {
                            Task {
                                do { try await AdminAPI.revokeSession(s.id); await reload() }
                                catch { toast.error(error) }
                            }
                        }
                        .buttonStyle(.borderless).font(.caption.weight(.bold))
                    }
                    .adminRow()
                }
            }
        }
    }
}

struct AdminAuditView: View {
    var body: some View {
        AdminLoadedList(title: "Historique", emptyIcon: "clock",
                        emptyTitle: "Historique vide", emptyMessage: "Les connexions et actions de sécurité apparaîtront ici.",
                        load: AdminAPI.auditLog) { items, _ in
            Section {
                ForEach(items) { a in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(a.action ?? "—").font(.subheadline).foregroundStyle(.white)
                        Text(AdminDates.dateTime(a.created_at)).font(.caption).foregroundStyle(Nova.secondary)
                    }
                    .adminRow()
                }
            }
        }
    }
}

// MARK: Calendrier

struct AdminCalendarView: View {
    var body: some View {
        AdminLoadedList(title: "Calendrier de publication", emptyIcon: "calendar",
                        emptyTitle: "Rien de programmé", emptyMessage: "Les publications programmées apparaîtront ici.",
                        load: { try await AdminAPI.scheduledPosts(profile: nil) }) { items, _ in
            ForEach(groups(items)) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.id)
                        .font(.headline)
                        .foregroundStyle(Nova.secondary)
                    ForEach(group.posts) { p in
                        scheduledRow(p)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    /// Ligne extraite du `ForEach` : gardée en ligne, elle dépassait ce que le compilateur
    /// accepte pour l'inférence de type (diagnostic « result builder » sur la ligne du `ForEach`).
    @ViewBuilder
    private func scheduledRow(_ p: ScheduledPostRow) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: p.kind == "photo" ? "photo" : (p.kind == "video" ? "play.rectangle" : "text.alignleft"))
                .foregroundStyle(Nova.cyan).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text("@\(p.username ?? "—") · \(p.publish_at.map { $0.formatted(date: .omitted, time: .shortened) } ?? "")")
                    .font(.caption.weight(.semibold)).foregroundStyle(Nova.secondary)
                Text(p.caption ?? "").font(.subheadline).foregroundStyle(.white).lineLimit(2)
            }
        }
        .adminRow()
    }

    /// Un jour et ses publications. Type explicite plutôt qu'un tuple : `ForEach` exige
    /// un élément Identifiable, et un couple `(String, [Row])` ne permet pas au compilateur
    /// de choisir l'identifiant (erreur de « result builder » à l'usage).
    private struct DayGroup: Identifiable {
        let id: String
        var posts: [ScheduledPostRow]
    }

    private func groups(_ items: [ScheduledPostRow]) -> [DayGroup] {
        let sorted = items.sorted { ($0.publish_at ?? .distantFuture) < ($1.publish_at ?? .distantFuture) }
        var out: [DayGroup] = []
        for p in sorted {
            let key = AdminDates.day(p.publish_at)
            if out.last?.id == key { out[out.count - 1].posts.append(p) } else { out.append(DayGroup(id: key, posts: [p])) }
        }
        return out
    }
}
