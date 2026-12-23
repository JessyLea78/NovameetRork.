import SwiftUI

/// LIVE hub: real running lives from the server, the user's co-host invitations,
/// and (for allowed accounts) a form to start a LIVE. No fake broadcasts.
struct LiveHubView: View {
    @Environment(Router.self) private var router
    @Environment(AppSession.self) private var session
    @State private var birthSheet = false
    @State private var birthDateMissing = false
    @State private var roles = RoleCenter.shared
    @State private var lives: [LiveRow] = []
    @State private var invitations: [LiveParticipantRow] = []
    @State private var pendingInvitations: [LiveInvitationRow] = []
    @State private var loading = true
    @State private var error: String?
    @State private var title = ""
    @State private var starting = false
    @State private var collective = false
    @State private var guests: [Profile] = []
    @State private var pickGuests = false

    /// Le formulaire est toujours proposé : le serveur (`start_live`) reste l'autorité
    /// finale (interrupteur OWNER, 18+). Un drapeau local périmé ne cache plus le bouton.
    private var canStart: Bool { true }
    private var liveSwitchedOff: Bool { roles.loadedFor != nil && !roles.isOwner && !roles.flag("live") }

    var body: some View {
        listBody
            .sheet(isPresented: $pickGuests) {
                FriendPickerSheet(title: "Inviter au LIVE", actionTitle: "Inviter") { p in
                    if !guests.contains(where: { $0.id == p.id }) && guests.count < 6 { guests.append(p) }
                    pickGuests = false
                    return "@\(p.username) ajouté"
                }
            }
            .sheet(isPresented: $birthSheet) {
                BirthDateEntrySheet(missing: birthDateMissing) { birthSheet = false; error = nil }
                    .presentationDetents([.medium, .large])
            }
    }

    private var listBody: some View {
        List {
            if canStart {
                Section {
                    TextField("Titre du LIVE", text: $title)
                        .foregroundStyle(.white)
                        .submitLabel(.go)
                    Picker("Type", selection: $collective) {
                        Text("Individuel").tag(false)
                        Text("Collectif").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if collective {
                        ForEach(guests) { g in
                            HStack {
                                Text("@\(g.username)").font(.subheadline).foregroundStyle(.white)
                                Spacer()
                                Button("Retirer") { guests.removeAll { $0.id == g.id } }
                                    .buttonStyle(.borderless).foregroundStyle(Nova.secondary)
                            }
                        }
                        if guests.count < 6 {
                            Button { pickGuests = true } label: {
                                Label("Inviter un co-animateur (\(guests.count)/6)", systemImage: "person.badge.plus")
                                    .foregroundStyle(Nova.cyan)
                            }
                        }
                    }
                    Button {
                        Task { await start() }
                    } label: {
                        HStack {
                            Label("Lancer le LIVE", systemImage: "dot.radiowaves.left.and.right")
                                .font(.headline)
                            Spacer()
                            if starting { ProgressView().tint(.white) }
                        }
                        .foregroundStyle(Nova.pink)
                    }
                    .disabled(starting || title.trimmingCharacters(in: .whitespaces).isEmpty || (collective && guests.isEmpty))
                } header: {
                    Text("Diffuser")
                } footer: {
                    Text(liveSwitchedOff
                         ? "Le LIVE est momentanément désactivé par NovaMeet. Vous pourrez diffuser dès sa réactivation."
                         : "Le LIVE est gratuit et réservé aux 18 ans et plus. Votre caméra et votre micro ne sont activés qu'après votre autorisation. Les spectateurs affichés sont réels.")
                }
                .listRowBackground(Nova.surface)
            }

            if !pendingInvitations.isEmpty {
                Section("Invitations LIVE") {
                    ForEach(pendingInvitations) { invite in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(invite.role == "cohost" ? "Invitation à co-animer" : "Invitation à commenter")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                Text("Vous pouvez accepter ou refuser; aucune diffusion ne démarre sans votre accord.")
                                    .font(.caption).foregroundStyle(Nova.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            Button("Refuser") { Task { await answer(invite, accept: false) } }
                                .buttonStyle(.borderless).foregroundStyle(Nova.secondary)
                            Button("Accepter") { Task { await answer(invite, accept: true) } }
                                .buttonStyle(.borderless).foregroundStyle(Nova.cyan)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listRowBackground(Nova.surface)
            }

            if !invitations.isEmpty {
                Section("Invitations co-hôte") {
                    ForEach(invitations) { inv in
                        HStack {
                            Text("Invitation à co-animer un LIVE")
                                .font(.subheadline).foregroundStyle(.white)
                            Spacer()
                            Button("Refuser") { Task { await answer(inv, accept: false) } }
                                .buttonStyle(.borderless).foregroundStyle(Nova.secondary)
                            Button("Rejoindre") { Task { await answer(inv, accept: true) } }
                                .buttonStyle(.borderless).foregroundStyle(Nova.cyan)
                        }
                    }
                }
                .listRowBackground(Nova.surface)
            }

            if !directInvitations.isEmpty {
                Section("Invitations LIVE") {
                    ForEach(directInvitations) { inv in
                        HStack {
                            Text(inv.role == "cohost" ? "Invitation à co-animer" : "Invitation à rejoindre le LIVE")
                                .font(.subheadline).foregroundStyle(.white)
                            Spacer()
                            Button("Ignorer") { Task { await answerDirect(inv, accept: false) } }
                                .buttonStyle(.borderless).foregroundStyle(Nova.secondary)
                            Button("Rejoindre") { Task { await answerDirect(inv, accept: true) } }
                                .buttonStyle(.borderless).foregroundStyle(Nova.cyan)
                        }
                    }
                }
                .listRowBackground(Nova.surface)
            }

            Section("En direct maintenant") {
                if loading {
                    ProgressView().tint(.white).frame(maxWidth: .infinity)
                } else if lives.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "antenna.radiowaves.left.and.right.slash")
                            .font(.system(size: 28)).foregroundStyle(Nova.secondary)
                        Text("Aucun live disponible")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        Text("Les diffusions apparaîtront ici dès qu'elles commenceront.")
                            .font(.caption).foregroundStyle(Nova.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                } else {
                    ForEach(lives) { live in
                        Button {
                            Haptics.tap()
                            router.push(.liveRoom(live.id))
                        } label: {
                            HStack(spacing: 12) {
                                Text("LIVE")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(Nova.pink, in: Capsule())
                                    .foregroundStyle(.white)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(live.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    Text(live.startedAt, style: .relative)
                                        .font(.caption).foregroundStyle(Nova.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Nova.secondary)
                            }
                        }
                    }
                }
            }
            .listRowBackground(Nova.surface)

            if let error {
                Section {
                    Text(error).font(.footnote).foregroundStyle(Nova.amber)
                    if birthDateMissing {
                        Button("Renseigner ma date de naissance") { birthSheet = true }
                            .foregroundStyle(Nova.cyan)
                    } else if error.contains("18 ans") {
                        Button("Ma date est erronée : demander une correction") { birthSheet = true }
                            .foregroundStyle(Nova.cyan)
                    }
                }
                .listRowBackground(Nova.surface)
            }
        }
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.5))
        .navigationTitle("LIVE")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .refreshable { await load() }
        .task {
            await roles.refresh(accountId: session.accountId)
            await load()
        }
        .onChange(of: router.tab) { _, tab in
            guard tab == .live else { return }
            Task { await load() }
        }
    }

    private func load() async {
        do {
            async let l = API.runningLives()
            async let i = API.myLiveInvitations()
            async let pending = API.pendingLiveInvitations()
            lives = try await l
            invitations = (try? await i) ?? []
            pendingInvitations = (try? await pending) ?? []
            error = nil
        } catch {
            self.error = friendlyLiveMessage(error)
        }
        loading = false
    }

    private func start() async {
        starting = true
        defer { starting = false }
        do {
            let live = try await API.startLive(title: title.trimmingCharacters(in: .whitespaces),
                                               kind: collective ? "collective" : "individual",
                                               cohostIds: collective ? guests.map(\.id) : [])
            if collective { API.notifyLiveCohostInvitations(live.id) }
            title = ""
            guests = []
            collective = false
            router.push(.liveRoom(live.id))
        } catch {
            self.error = friendlyLiveMessage(error)
            if String(describing: error).lowercased().contains("live_adults_only") {
                let birth = try? await API.privateProfile()
                birthDateMissing = birth?.birthDate == nil
                if birthDateMissing {
                    self.error = "Le LIVE est réservé aux 18 ans et plus, et votre date de naissance n'est pas encore renseignée."
                    birthSheet = true
                }
            }
        }
    }

    private func answer(_ inv: LiveParticipantRow, accept: Bool) async {
        do {
            try await API.answerCohostInvitation(inv.liveId, accept: accept)
            if accept { router.push(.liveRoom(inv.liveId)) }
            await load()
        } catch {
            self.error = friendlyLiveMessage(error)
        }
    }

    private func answer(_ invite: LiveInvitationRow, accept: Bool) async {
        do {
            _ = try await API.respondToLiveInvitation(invite.id, accept: accept)
            pendingInvitations.removeAll { $0.id == invite.id }
            if accept { router.push(.liveRoom(invite.liveId)) }
            await load()
        } catch {
            self.error = friendlyLiveMessage(error)
        }
    }
}
