import SwiftUI
import PhotosUI

struct EditProfileView: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @Environment(\.dismiss) private var dismiss

    @State private var firstName = ""
    @State private var lastName = ""
    @State private var displayName = ""
    @State private var username = ""
    @State private var bio = ""
    @State private var showLocation = true
    @State private var isPrivate = false
    @State private var spoken: [String] = []
    @State private var learning: [String] = []
    @State private var avatarItem: PhotosPickerItem?
    @State private var bannerItem: PhotosPickerItem?
    @State private var newAvatar: UIImage?
    @State private var newBanner: UIImage?
    @State private var usernameOK: Bool? = true
    @State private var saving = false
    @State private var error: String?
    @State private var loaded = false
    @State private var musicTracks: [StoryMusicTrack] = []
    @State private var selectedMusic: ProfileMusic?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    PhotosPicker(selection: $avatarItem, matching: .images) {
                        ZStack(alignment: .bottomTrailing) {
                            Group {
                                if let newAvatar { Image(uiImage: newAvatar).resizable().scaledToFill() }
                                else { Avatar(url: session.profile?.avatarURL, name: session.profile?.name ?? "", size: 84) }
                            }
                            .frame(width: 84, height: 84).clipShape(Circle())
                            Image(systemName: "camera.fill").font(.caption).foregroundStyle(.white)
                                .frame(width: 28, height: 28).background(Nova.gradient, in: Circle())
                        }
                    }
                    .accessibilityLabel("Changer la photo de profil")
                    PhotosPicker(selection: $bannerItem, matching: .images) {
                        ZStack {
                            if let newBanner { Image(uiImage: newBanner).resizable().scaledToFill() }
                            else if let url = session.profile?.bannerURL { RemoteImage(url: url) }
                            else { LinearGradient(colors: [Nova.blue.opacity(0.6), Nova.violet.opacity(0.6)], startPoint: .leading, endPoint: .trailing) }
                            Label("Bannière", systemImage: "photo").font(.caption.bold()).foregroundStyle(.white)
                                .padding(6).background(.black.opacity(0.4), in: Capsule())
                        }
                        .frame(height: 84).frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .accessibilityLabel("Changer la bannière")
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
            }
            Section("Identité") {
                TextField("Prénom", text: $firstName).textContentType(.givenName)
                TextField("Nom", text: $lastName).textContentType(.familyName)
                TextField("Nom affiché", text: $displayName)
                VStack(alignment: .leading, spacing: 4) {
                    TextField("Nom d'utilisateur", text: $username)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of: username) { _, v in
                            let cleaned = v.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" }
                            if cleaned != v { username = cleaned }
                        }
                    if usernameOK == false {
                        Text("Indisponible ou format invalide").font(.caption).foregroundStyle(Nova.danger)
                    } else if usernameOK == nil {
                        Text("Vérification…").font(.caption).foregroundStyle(Nova.secondary)
                    }
                }
            }
            Section("Bio") {
                TextField("Parlez de vous…", text: $bio, axis: .vertical).lineLimit(3...6)
                    .onChange(of: bio) { _, v in if v.count > 160 { bio = String(v.prefix(160)) } }
                Text("\(bio.count)/160").font(.caption).foregroundStyle(Nova.secondary)
            }
            Section {
                NavigationLink {
                    LanguagePickerView(title: "Langues parlées", selection: $spoken, limit: 6, excluded: [])
                } label: {
                    LabeledContent("Je parle", value: summary(spoken))
                }
                NavigationLink {
                    LanguagePickerView(title: "Langues apprises", selection: $learning, limit: 4, excluded: spoken)
                } label: {
                    LabeledContent("J'apprends", value: summary(learning))
                }
            } header: { Text("Langues") } footer: {
                Text("Utilisées pour l'échange linguistique du Passeport : vous verrez les membres qui apprennent vos langues ou parlent celles que vous apprenez.")
            }
            Section {
                if let sel = selectedMusic {
                    HStack {
                        Image(systemName: "music.note").foregroundStyle(Nova.cyan)
                        VStack(alignment: .leading) {
                            Text(sel.title).foregroundStyle(.white)
                            if let a = sel.artist { Text(a).font(.caption).foregroundStyle(Nova.secondary) }
                        }
                        Spacer()
                        Button("Retirer", role: .destructive) { selectedMusic = nil }
                    }
                } else {
                    Text("Aucune musique").foregroundStyle(Nova.secondary)
                }
                ForEach(musicTracks) { t in
                    Button {
                        selectedMusic = ProfileMusic(title: t.title, url: t.url, artist: t.artist, duration: t.duration, category: t.category.rawValue)
                    } label: {
                        HStack {
                            Image(systemName: selectedMusic?.url == t.url ? "checkmark.circle.fill" : "music.note")
                                .foregroundStyle(selectedMusic?.url == t.url ? Nova.cyan : Nova.secondary)
                            VStack(alignment: .leading) {
                                Text(t.title).foregroundStyle(.white)
                                Text("\(t.artist) · \(t.category.label)").font(.caption).foregroundStyle(Nova.secondary)
                            }
                            Spacer()
                        }
                    }
                }
                if musicTracks.isEmpty { ProgressView().tint(.white) }
            } header: { Text("Musique du profil") } footer: {
                Text("Les visiteurs pourront l'écouter depuis votre profil avec le bouton lecture. Aucune lecture automatique.")
            }
            Section {
                Toggle("Afficher ma ville, mon pays et mon heure locale", isOn: $showLocation)
                Toggle("Compte privé", isOn: $isPrivate)
            } header: { Text("Visibilité") } footer: {
                Text("Compte privé : vos publications et stories ne sont visibles que par vos amis (abonnements mutuels). Pays et ville sont définis à l'inscription ; votre fuseau horaire est mis à jour à chaque enregistrement.")
            }
            if let error {
                Section { ErrorBanner(message: error) }.listRowBackground(Color.clear)
            }
        }
        .tint(Nova.violet)
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.5))
        .navigationTitle("Modifier le profil")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if saving { ProgressView() } else {
                    Button("Enregistrer") { save() }.fontWeight(.semibold)
                        .disabled(usernameOK != true || username.count < 3)
                }
            }
        }
        .task { if musicTracks.isEmpty { musicTracks = await StoryMusicCatalog.allTracks() } }
        .onAppear(perform: fill)
        .onChange(of: avatarItem) { _, item in
            guard let item else { return }
            Task { newAvatar = try? await item.loadUIImage() }
        }
        .onChange(of: bannerItem) { _, item in
            guard let item else { return }
            Task { newBanner = try? await item.loadUIImage() }
        }
        .task(id: username) { await checkUsername() }
    }

    private func fill() {
        guard !loaded, let p = session.profile else { return }
        loaded = true
        firstName = p.firstName ?? ""
        lastName = p.lastName ?? ""
        displayName = p.displayName ?? ""
        username = p.username
        bio = p.bio ?? ""
        showLocation = p.showLocation
        isPrivate = p.isPrivate
        spoken = p.spoken
        learning = p.learning
        selectedMusic = p.profileMusic
    }

    private func summary(_ codes: [String]) -> String {
        codes.isEmpty ? "Aucune" : codes.map(Borders.languageName).joined(separator: ", ")
    }

    private func checkUsername() async {
        guard let current = session.profile?.username else { return }
        if username == current { usernameOK = true; return }
        guard username.range(of: "^[a-z0-9._]{3,30}$", options: .regularExpression) != nil else { usernameOK = false; return }
        usernameOK = nil
        try? await Task.sleep(for: .milliseconds(400))
        if Task.isCancelled { return }
        usernameOK = (try? await session.usernameAvailable(username)) ?? false
    }

    private func save() {
        guard let p = session.profile else { return }
        error = nil
        saving = true
        Task {
            do {
                var avatarUrl = p.avatarUrl
                var bannerUrl = p.bannerUrl
                if let newAvatar { avatarUrl = try await MediaService.uploadImage(newAvatar).url }
                if let newBanner { bannerUrl = try await MediaService.uploadImage(newBanner).url }
                try await API.updateProfile(p.id, ProfileUpdate(
                    username: username,
                    firstName: firstName.trimmingCharacters(in: .whitespaces),
                    lastName: lastName.trimmingCharacters(in: .whitespaces),
                    displayName: displayName.trimmingCharacters(in: .whitespaces),
                    bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
                    avatarUrl: avatarUrl,
                    bannerUrl: bannerUrl,
                    showLocation: showLocation,
                    isPrivate: isPrivate,
                    spokenLanguages: spoken,
                    learningLanguages: learning.filter { !spoken.contains($0) },
                    timezone: TimeZone.current.identifier,
                    updatedAt: Date()
                ))
                try await API.setProfileMusic(selectedMusic)
                await session.loadProfile()
                toast.show("Profil mis à jour.")
                dismiss()
            } catch {
                self.error = friendlyMessage(error)
                Haptics.error()
            }
            saving = false
        }
    }
}
