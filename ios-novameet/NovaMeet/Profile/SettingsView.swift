import SwiftUI

struct SettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @Environment(\.openURL) private var openURL

    @State private var confirmSignOut = false
    @State private var confirmEverywhere = false
    @State private var showDelete = false
    @State private var busy = false
    @AppStorage(LaunchSound.settingKey) private var launchSoundOn = true
    @State private var showPresence: Bool?
    @State private var invisible = false
    @State private var roles = RoleCenter.shared
    @State private var miniNova = MiniNovaCoach.shared
    @State private var confirmMiniNovaReset = false
    @State private var showInviteCode = false

    /// Editorial identities (official profiles) see only what concerns their content, never account or admin settings.
    private var actingAsManaged: Bool { session.userId != session.accountId }

    var body: some View {
        @Bindable var miniNova = miniNova
        List {
            if roles.isOwner || roles.isFounder {
                Section {
                    if roles.isOwner {
                        NavigationLink(value: Route.ownerAdmin) { row("Centre OWNER", "crown.fill", Nova.founderGold) }
                        NavigationLink(value: Route.live) { row("LIVE", "dot.radiowaves.left.and.right", Nova.pink) }
                    }
                    NavigationLink(value: Route.founderSpace) { row("Espace fondateur", "seal.fill", Nova.founderGold) }
                    if roles.hasFounderReferral {
                        NavigationLink(value: Route.referral) { row("Mon parrainage", "person.2.wave.2.fill", Nova.founderGold) }
                    }
                    NavigationLink(value: Route.rewards) { row("Nova Rewards", "sparkles", Nova.founderGold) }
                } header: { Text("Espace privé") } footer: {
                    Text("Visible uniquement par OWNER et les membres fondateurs.")
                }
            }
            if actingAsManaged, let uid = session.userId {
                Section("Profil officiel") {
                    NavigationLink(value: Route.profileStats(uid)) { row("Statistiques du profil", "chart.bar.xaxis", Nova.cyan) }
                }
            }
            Section("Compte") {
                NavigationLink { ChannelsView() } label: { row("Chaînes communautaires", "megaphone.fill", Nova.cyan) }
                NavigationLink { TrendsView() } label: { row("Nova Trends", "flame.fill", Nova.pink) }
                NavigationLink { SocialSpaceView() } label: { row("Espace social", "person.2.crop.square.stack.fill", Nova.violet) }
                NavigationLink { MemoriesView() } label: { row("Nova Memories", "clock.arrow.circlepath", Nova.cyan) }
                NavigationLink(value: Route.editProfile) { row("Modifier le profil", "person.crop.circle", Nova.cyan) }
                NavigationLink(value: Route.changePassword) { row("Mot de passe", "key.fill", Nova.blue) }
                NavigationLink(value: Route.security) {
                    HStack {
                        row("Sécurité et 2FA", "lock.shield.fill", Nova.mint)
                        Spacer()
                        if !session.emailConfirmed {
                            Text("E-mail à confirmer").font(.caption).foregroundStyle(Nova.amber)
                        }
                    }
                }
                Button { showInviteCode = true } label: { row("Saisir un code d'invitation", "key.fill", Nova.pink) }
                NavigationLink(value: Route.certification) { row("Certification du compte", "checkmark.seal.fill", Nova.blue) }
                LabeledContent {
                    Text(session.email ?? "—").foregroundStyle(Nova.secondary)
                } label: { row("Adresse e-mail", "envelope.fill", Nova.violet) }
            }
            Section {
                NavigationLink(value: Route.blocked) { row("Comptes bloqués", "hand.raised.fill", Nova.pink) }
                NavigationLink { PermissionsView() } label: { row("Autorisations de l'application", "lock.shield.fill", Nova.cyan) }
                NavigationLink(value: Route.editProfile) { row("Compte privé et localisation", "lock.fill", Nova.blue) }
                Toggle(isOn: Binding(get: { showPresence ?? true }, set: { setPresence($0) })) {
                    row("Afficher mon statut en ligne", "circle.fill", Nova.mint)
                }
                .tint(Nova.mint)
                .disabled(showPresence == nil)
                Toggle(isOn: Binding(get: { invisible }, set: { setInvisible($0) })) {
                    row("Mode invisible", "eye.slash.fill", Nova.violet)
                }
                .tint(Nova.violet)
            } header: { Text("Confidentialité et sécurité") } footer: {
                Text("Vos amis et vos contacts de messagerie voient un point vert quand vous utilisez NovaMeet. Aucun historique de connexion n'est conservé ni affiché.")
            }
            Section("Notifications") {
                NavigationLink(value: Route.notificationPrefs) { row("Préférences", "bell.badge.fill", Nova.violet) }
            }
            Section {
                Toggle(isOn: $launchSoundOn) { row("Son de démarrage", "speaker.wave.2.fill", Nova.cyan) }
                    .tint(Nova.cyan)
            } header: { Text("Expérience") } footer: {
                Text("Courte signature sonore jouée à l'ouverture de NovaMeet. Elle respecte le mode silencieux de l'iPhone.")
            }
            Section {
                Toggle(isOn: $miniNova.enabled) {
                    HStack(spacing: 12) {
                        MiniNovaMascot(size: 30, expression: .happy)
                            .frame(width: 38, height: 38)
                        Text("Mini Nova").foregroundStyle(.white)
                    }
                }
                .tint(Nova.cyan)
                NavigationLink(value: Route.miniNovaTips) { row("Conseils de Mini Nova", "list.bullet.clipboard.fill", Nova.violet) }
                Button { confirmMiniNovaReset = true } label: { row("Revoir les conseils de Mini Nova", "arrow.counterclockwise", Nova.cyan) }
            } header: { Text("Ambiance et aide") } footer: {
                Text("Mini Nova peut vous donner des conseils d'utilisation à tout moment dans l'app.")
            }
            Section {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    HStack {
                        row("Langue de l'app", "globe", Nova.cyan)
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Nova.secondary)
                    }
                }
                if let p = session.profile {
                    LabeledContent { Text(SignUpFlowView.countryName(p.country ?? "—")).foregroundStyle(Nova.secondary) } label: { row("Pays", "flag.fill", Nova.blue) }
                    LabeledContent { Text(p.city ?? "—").foregroundStyle(Nova.secondary) } label: { row("Ville", "building.2.fill", Nova.violet) }
                    LabeledContent { Text(TimeZone.current.identifier).foregroundStyle(Nova.secondary) } label: { row("Fuseau horaire", "clock.fill", Nova.cyan) }
                }
            } header: { Text("Langue et région") } footer: {
                Text("Le pays et la ville sont choisis à l'inscription. Le fuseau horaire est détecté automatiquement.")
            }
            Section("Informations") {
                NavigationLink(value: Route.legal(.privacy)) { row("Politique de confidentialité", "hand.raised.square.fill", Nova.blue) }
                NavigationLink(value: Route.legal(.terms)) { row("Conditions d'utilisation", "doc.text.fill", Nova.violet) }
                LabeledContent {
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0").foregroundStyle(Nova.secondary)
                } label: { row("Version", "info.circle.fill", Nova.secondary) }
            }
            Section {
                linkRow("Site officiel NovaMeet", "safari.fill", Nova.blue, NovaLinks.website)
                linkRow("Centre d'assistance", "lifepreserver.fill", Nova.cyan, NovaLinks.support)
                linkRow("Politique de confidentialité (site)", "lock.shield.fill", Nova.violet, NovaLinks.privacyPolicy)
                linkRow("Contacter le support", "envelope.fill", Nova.cyan, NovaLinks.mail(NovaLinks.supportEmail, subject: "Assistance NovaMeet"), detail: NovaLinks.supportEmail)
                linkRow("Données personnelles", "hand.raised.fill", Nova.violet, NovaLinks.mail(NovaLinks.privacyEmail, subject: "Données personnelles NovaMeet"), detail: NovaLinks.privacyEmail)
                linkRow("Nous contacter", "paperplane.fill", Nova.blue, NovaLinks.mail(NovaLinks.contactEmail, subject: "Contact NovaMeet"), detail: NovaLinks.contactEmail)
            } header: { Text("Aide et contact") } footer: {
                Text("Réponse sous 24 à 72 h. Les signalements de harcèlement sont traités en priorité.")
            }
            Section {
                Button { confirmSignOut = true } label: { row("Se déconnecter", "rectangle.portrait.and.arrow.right", .orange) }
                Button { confirmEverywhere = true } label: { row("Déconnecter tous les appareils", "iphone.and.arrow.forward", .orange) }
            }
            Section {
                Button(role: .destructive) { showDelete = true } label: {
                    row("Supprimer mon compte", "trash.fill", Nova.danger)
                }
            } footer: {
                Text("La suppression est immédiate et efface définitivement votre profil, vos publications, vos messages et vos médias. Si vous n'avez plus accès à l'app, écrivez à \(NovaLinks.privacyEmail).")
            }
            Color.clear.frame(height: 20).listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.5))
        .navigationTitle("Paramètres")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .disabled(busy)
        .overlay { if busy { ProgressView().tint(.white).padding(24).glass(20) } }
        .confirmationDialog("Se déconnecter ?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Se déconnecter", role: .destructive) { signOut(everywhere: false) }
        }
        .confirmationDialog("Revoir les conseils de Mini Nova ?", isPresented: $confirmMiniNovaReset, titleVisibility: .visible) {
            Button("Tout réinitialiser", role: .destructive) { miniNova.resetAll() }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Tous les conseils pourront être affichés à nouveau, une fois chacun.") }
        .confirmationDialog("Déconnecter tous les appareils ?", isPresented: $confirmEverywhere, titleVisibility: .visible) {
            Button("Tout déconnecter", role: .destructive) { signOut(everywhere: true) }
        } message: { Text("Vous devrez vous reconnecter partout, y compris sur cet iPhone.") }
        .sheet(isPresented: $showDelete) { DeleteAccountSheet() }
        .sheet(isPresented: $showInviteCode) { InvitationSheet(code: "") }
        .task {
            if showPresence == nil, let p = try? await API.privateProfile() { showPresence = !(p.hidePresence ?? false) }
            invisible = session.profile?.invisible ?? false
        }
        .task(id: session.accountId) { await roles.refresh(accountId: session.accountId) }
    }

    private func setInvisible(_ on: Bool) {
        let previous = invisible
        invisible = on
        Task {
            do {
                try await API.setInvisible(on)
                session.profile?.invisible = on
                toast.show(on ? "Mode invisible activé : votre présence et vos accusés de lecture sont masqués." : "Mode invisible désactivé.")
            } catch {
                invisible = previous
                toast.error(error)
            }
        }
    }

    private func setPresence(_ show: Bool) {
        let previous = showPresence
        showPresence = show
        Task {
            do {
                try await API.updateHidePresence(!show)
                // Applies right away: hiding removes the current status from the server.
                if show { PresenceCenter.shared.goOnline() } else { await API.presencePing(online: false) }
            } catch {
                showPresence = previous
                toast.error(error)
            }
        }
    }

    private func row(_ title: String, _ icon: String, _ color: Color) -> some View {
        Label {
            Text(title).foregroundStyle(.white)
        } icon: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func linkRow(_ title: String, _ icon: String, _ color: Color, _ url: URL, detail: String? = nil) -> some View {
        Button { openURL(url) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    row(title, icon, color)
                }
                Spacer()
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(Nova.secondary).lineLimit(1).minimumScaleFactor(0.7)
                }
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Nova.secondary)
            }
        }
        .accessibilityHint(detail ?? "Ouvre le site NovaMeet")
    }

    private func signOut(everywhere: Bool) {
        busy = true
        Task {
            do { try await session.signOut(everywhere: everywhere) } catch { toast.error(error) }
            busy = false
        }
    }
}

struct DeleteAccountSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var confirmText = ""
    @State private var deleting = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Nova.bg.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "exclamationmark.octagon.fill").font(.system(size: 44)).foregroundStyle(Nova.danger)
                    Text("Supprimer définitivement votre compte ?").font(.title2.bold()).foregroundStyle(.white)
                    Text("Votre profil, vos publications, stories, commentaires, messages et fichiers seront effacés. Cette action est irréversible.")
                        .foregroundStyle(Nova.secondary)
                    Text("Tapez SUPPRIMER pour confirmer").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    NovaField(icon: "trash", placeholder: "SUPPRIMER", text: $confirmText, capitalization: .characters)
                    if let error { ErrorBanner(message: error) }
                    Spacer()
                    Button {
                        delete()
                    } label: {
                        ZStack {
                            if deleting { ProgressView().tint(.white) } else { Text("Supprimer mon compte").font(.headline) }
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 54)
                        .background(Nova.danger, in: Capsule())
                    }
                    .disabled(confirmText != "SUPPRIMER" || deleting)
                    .opacity(confirmText == "SUPPRIMER" ? 1 : 0.5)
                }
                .padding(24)
            }
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Annuler") { dismiss() }.disabled(deleting) } }
            .novaNavBar()
        }
        .interactiveDismissDisabled(deleting)
        .presentationBackground(Nova.bg)
    }

    private func delete() {
        error = nil
        deleting = true
        Task {
            do {
                try await session.deleteAccount()
            } catch {
                self.error = friendlyMessage(error)
                deleting = false
            }
        }
    }
}

struct ChangePasswordView: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var newPassword = ""
    @State private var confirm = ""
    @State private var saving = false
    @State private var error: String?

    private var valid: Bool {
        !current.isEmpty && newPassword.count >= 8 && newPassword.contains(where: \.isLetter) && newPassword.contains(where: \.isNumber) && newPassword == confirm
    }

    var body: some View {
        ZStack {
            NovaBackground(intensity: 0.5)
            ScrollView {
                VStack(spacing: 14) {
                    NovaField(icon: "lock", placeholder: "Mot de passe actuel", text: $current, secure: true, content: .password)
                    NovaField(icon: "lock.badge.plus", placeholder: "Nouveau mot de passe", text: $newPassword, secure: true, content: .newPassword)
                    NovaField(icon: "lock.rotation", placeholder: "Confirmer", text: $confirm, secure: true, content: .newPassword)
                    Text("Au moins 8 caractères, avec des lettres et des chiffres.").font(.footnote).foregroundStyle(Nova.secondary)
                    if let error { ErrorBanner(message: error) }
                    GradientButton(title: "Mettre à jour", loading: saving, enabled: valid, action: save)
                }
                .padding(20)
            }
        }
        .navigationTitle("Mot de passe")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
    }

    private func save() {
        guard let email = session.email else { error = "Ce compte n'a pas d'adresse e-mail associée."; return }
        error = nil
        saving = true
        Task {
            do {
                // Re-authenticate first so a stolen unlocked phone can't change the password silently.
                try await session.signIn(email: email, password: current)
                try await session.updatePassword(newPassword)
                toast.show("Mot de passe modifié.")
                dismiss()
            } catch {
                let msg = friendlyMessage(error)
                self.error = msg.contains("incorrect") ? "Le mot de passe actuel est incorrect." : msg
            }
            saving = false
        }
    }
}

struct BlockedAccountsView: View {
    @Environment(ToastCenter.self) private var toast
    @State private var entries: [BlockedEntry] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        List {
            if let error { ErrorBanner(message: error).listRowBackground(Color.clear) }
            ForEach(entries) { e in
                HStack(spacing: 12) {
                    Avatar(url: e.blocked?.avatarURL, name: e.blocked?.name ?? "?", size: 44)
                    VStack(alignment: .leading) {
                        Text(e.blocked?.name ?? "Utilisateur").foregroundStyle(.white)
                        Text("@\(e.blocked?.username ?? "")").font(.caption).foregroundStyle(Nova.secondary)
                    }
                    Spacer()
                    Button("Débloquer") { unblock(e) }
                        .buttonStyle(.bordered).tint(Nova.cyan)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.5))
        .overlay {
            if loading { ProgressView().tint(Nova.secondary) }
            else if entries.isEmpty && error == nil {
                EmptyState(icon: "hand.raised", title: "Aucun compte bloqué", message: "Les personnes que vous bloquez apparaîtront ici.")
            }
        }
        .navigationTitle("Comptes bloqués")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task {
            do { entries = try await API.blocked() } catch { self.error = friendlyMessage(error) }
            loading = false
        }
    }

    private func unblock(_ e: BlockedEntry) {
        Task {
            do {
                try await API.unblock(e.blockedId)
                entries.removeAll { $0.id == e.id }
                toast.show("Compte débloqué.")
            } catch { toast.error(error) }
        }
    }
}

struct NotificationPrefsView: View {
    @Environment(ToastCenter.self) private var toast
    @State private var likes = true
    @State private var comments = true
    @State private var follows = true
    @State private var messages = true
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Toggle("J'aime", isOn: $likes)
                Toggle("Commentaires", isOn: $comments)
                Toggle("Nouveaux abonnés", isOn: $follows)
                Toggle("Messages", isOn: $messages)
            } footer: {
                Text("Les types désactivés n'apparaissent plus dans votre liste de notifications NovaMeet. « Messages » contrôle aussi les alertes de nouveaux messages sur l'iPhone. Les appels entrants sonnent toujours, sauf si vous bloquez la personne.")
            }
            .disabled(!loaded)
            soundSection
            if let error { Section { ErrorBanner(message: error) }.listRowBackground(Color.clear) }
        }
        .tint(Nova.violet)
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.5))
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task {
            do {
                if let p = try await API.privateProfile() {
                    likes = p.notifyLikes; comments = p.notifyComments; follows = p.notifyFollows; messages = p.notifyMessages
                }
                loaded = true
            } catch { self.error = friendlyMessage(error) }
        }
        .onChange(of: [likes, comments, follows, messages]) { _, _ in
            guard loaded else { return }
            Task {
                do {
                    try await API.updateNotificationPrefs(NotificationPrefsUpdate(notifyLikes: likes, notifyComments: comments, notifyFollows: follows, notifyMessages: messages))
                } catch { toast.error(error) }
            }
        }
        .onChange(of: [sounds.enabled, sounds.messages, sounds.invites]) { _, _ in sounds.syncToServer() }
    }

    @State private var sounds = SoundCenter.shared

    private var soundSection: some View {
        @Bindable var sounds = sounds
        return Section {
            Toggle("Sons NovaMeet", isOn: $sounds.enabled)
            Group {
                soundRow("Messages", isOn: $sounds.messages, sound: .message)
                soundRow("J'aime, commentaires, abonnés", isOn: $sounds.social, sound: .social)
                soundRow("Invitations NovaGames", isOn: $sounds.invites, sound: .invite)
                soundRow("Sonnerie d'appel", isOn: $sounds.calls, sound: .ring)
                HStack(spacing: 12) {
                    Button {
                        Haptics.tap()
                        GameSFX.shared.preview(.win)
                    } label: {
                        Image(systemName: "play.circle.fill").font(.title3).foregroundStyle(Nova.cyan)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Écouter Effets des jeux")
                    Toggle("Effets des jeux", isOn: $sounds.games)
                }
            }
            .disabled(!sounds.enabled)
        } header: {
            Text("Sons")
        } footer: {
            Text("Sons originaux NovaMeet. Ils respectent le mode silencieux de l'iPhone et ne jouent jamais pendant un appel. Touchez ▶︎ pour écouter.")
        }
    }

    private func soundRow(_ title: String, isOn: Binding<Bool>, sound: SoundCenter.Sound) -> some View {
        HStack(spacing: 12) {
            Button {
                Haptics.tap()
                SoundCenter.shared.preview(sound)
            } label: {
                Image(systemName: "play.circle.fill").font(.title3).foregroundStyle(Nova.cyan)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Écouter \(title)")
            Toggle(title, isOn: isOn)
        }
    }
}
