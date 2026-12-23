import SwiftUI

/// Lets a post owner add, move, or remove tags on an already-published classic photo.
/// Every save is validated again by the database trigger and its selected-profile UUID list.
struct EditPhotoTagsSheet: View {
    let post: Post
    var onSaved: ([PostPhotoTag], [UUID]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toast
    @State private var tags: [PostPhotoTag]
    @State private var profiles: [UUID: Profile] = [:]
    @State private var query = ""
    @State private var results: [Profile] = []
    @State private var pendingProfileId: UUID?
    @State private var loading = true
    @State private var saving = false
    @State private var error: String?
    @FocusState private var searchFocused: Bool

    init(post: Post, onSaved: @escaping ([PostPhotoTag], [UUID]) -> Void) {
        self.post = post
        self.onSaved = onSaved
        _tags = State(initialValue: post.photoTags?.positionedTags ?? [])
    }

    private var selectedIds: [UUID] { Array(Set((post.taggedProfileIds ?? []) + tags.map(\.profileId))) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let error {
                        ErrorBanner(message: error)
                    }
                    if let ref = post.media {
                        GeometryReader { geo in
                            ZStack {
                                ResolvedMedia(ref: ref) { url in
                                    RemoteImage(url: url, contentMode: post.fillsFrame ? .fill : .fit)
                                }
                                ForEach(tags.filter(\.isNormalized)) { tag in
                                    if let profile = profiles[tag.profileId],
                                       let point = PhotoTagPlacement.point(
                                        x: tag.x, y: tag.y,
                                        mediaAspect: post.mediaAspect ?? Double(post.displayAspect),
                                        frame: geo.size, fill: post.fillsFrame) {
                                        Button { pendingProfileId = tag.profileId } label: {
                                            Text("@\(profile.username)")
                                                .font(.caption2.weight(.bold)).foregroundStyle(.white)
                                                .padding(.horizontal, 8).padding(.vertical, 5)
                                                .background(.black.opacity(0.78), in: Capsule())
                                                .overlay(Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1))
                                        }
                                        .buttonStyle(.plain).position(point)
                                    }
                                }
                                if pendingProfileId != nil {
                                    Color.clear.contentShape(Rectangle())
                                        .onTapGesture(coordinateSpace: .local) { point in
                                            guard let id = pendingProfileId,
                                                  let coordinates = PhotoTagPlacement.coordinates(
                                                    at: point,
                                                    mediaAspect: post.mediaAspect ?? Double(post.displayAspect),
                                                    frame: geo.size, fill: post.fillsFrame) else { return }
                                            setPosition(id, x: coordinates.x, y: coordinates.y)
                                        }
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .frame(height: 360)
                    }

                    if let pendingProfileId, let profile = profiles[pendingProfileId] {
                        Label("Touchez la photo pour placer ou déplacer @\(profile.username)", systemImage: "hand.tap")
                            .font(.caption.weight(.semibold)).foregroundStyle(Nova.cyan)
                    } else {
                        Text("Sélectionnez un profil puis touchez la photo. Les marquages peuvent être déplacés ou retirés.")
                            .font(.caption).foregroundStyle(Nova.secondary)
                    }

                    if tags.isEmpty {
                        Text("Aucun profil marqué.").font(.caption).foregroundStyle(Nova.secondary)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(tags) { tag in
                                HStack(spacing: 8) {
                                    Text("@\(profiles[tag.profileId]?.username ?? "profil")")
                                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    Spacer()
                                    Button("Déplacer") { pendingProfileId = tag.profileId }
                                        .font(.caption.weight(.semibold)).foregroundStyle(Nova.cyan)
                                    Button(role: .destructive) { remove(tag.profileId) } label: {
                                        Image(systemName: "trash").foregroundStyle(Nova.danger)
                                    }.accessibilityLabel("Retirer le marquage")
                                }
                                .padding(10).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }

                    TextField("Rechercher un profil à marquer", text: $query)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($searchFocused).padding(12)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                    ForEach(results.filter { $0.id != post.userId }) { profile in
                        Button {
                            profiles[profile.id] = profile
                            pendingProfileId = profile.id
                            if !tags.contains(where: { $0.profileId == profile.id }) {
                                tags.append(PostPhotoTag(profileId: profile.id, x: 0.5, y: 0.5))
                            }
                            query = ""
                            results = []
                            searchFocused = false
                        } label: {
                            HStack(spacing: 10) {
                                Avatar(url: profile.avatarURL, name: profile.name, size: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(profile.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    Text("@\(profile.username)").font(.caption).foregroundStyle(Nova.secondary)
                                }
                                Spacer()
                                Image(systemName: tags.contains(where: { $0.profileId == profile.id }) ? "checkmark.circle.fill" : "plus.circle")
                                    .foregroundStyle(Nova.cyan)
                            }
                            .padding(8).background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(Nova.bg)
            .navigationTitle("Modifier les marquages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(saving ? "Enregistrement…" : "Enregistrer") { save() }
                        .disabled(saving || loading || pendingProfileId != nil)
                }
            }
            .novaNavBar()
        }
        .task { await loadProfiles() }
        .task(id: query) { await searchProfiles() }
    }

    private func loadProfiles() async {
        loading = true
        defer { loading = false }
        let ids = Array(Set(selectedIds))
        guard !ids.isEmpty else { return }
        do { profiles = Dictionary(uniqueKeysWithValues: try await API.profiles(ids: ids).map { ($0.id, $0) }) }
        catch { self.error = friendlyMessage(error) }
    }

    private func searchProfiles() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { results = []; return }
        do {
            try await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            results = try await API.searchProfiles(text)
        } catch {
            if !Task.isCancelled { results = [] }
        }
    }

    private func setPosition(_ id: UUID, x: Double, y: Double) {
        let tag = PostPhotoTag(profileId: id, x: min(max(x, 0), 1), y: min(max(y, 0), 1))
        if let index = tags.firstIndex(where: { $0.profileId == id }) { tags[index] = tag }
        else { tags.append(tag) }
        pendingProfileId = nil
        Haptics.soft()
    }

    private func remove(_ id: UUID) {
        tags.removeAll { $0.profileId == id }
        if pendingProfileId == id { pendingProfileId = nil }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                let selectedProfiles = Dictionary(uniqueKeysWithValues: profiles.values.map { ($0.username.lowercased(), $0.id) })
                let captionMentions = MentionSelection.resolve(post.caption, selectedProfiles: selectedProfiles).map(\.profileId)
                let ids = Array(Set(captionMentions + tags.map(\.profileId)))
                let storedTags = (post.photoTags ?? PostPhotoTagTextArray()).replacingPositionedTags(with: tags)
                try await API.updatePhotoTags(post: post.id, taggedProfileIds: ids, photoTags: storedTags)
                onSaved(tags, ids)
                Haptics.success()
                toast.show("Marquages photo mis à jour.")
                dismiss()
            } catch { toast.error(error) }
        }
    }
}
