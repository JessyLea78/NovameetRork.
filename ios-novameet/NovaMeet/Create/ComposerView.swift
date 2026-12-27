import SwiftUI
import PhotosUI
import AVKit
import AVFoundation
import UIKit

/// How a post's photo or video sits in its frame. Default: the whole media, never cut.
enum MediaFraming: String, CaseIterable, Identifiable {
    case original, fit, fill, crop
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: "Original"
        case .fit: "Ajuster"
        case .fill: "Remplir"
        case .crop: "Recadrer"
        }
    }
    var hint: String {
        switch self {
        case .original: "Le média entier, dans son format d'origine."
        case .fit: "Le média entier dans un cadre 4:5, avec des bandes si besoin."
        case .fill: "Remplit un cadre 4:5 : les bords peuvent être coupés à l'affichage."
        case .crop: "Choisissez un format et faites glisser l'image : seule la zone choisie est publiée."
        }
    }
}

enum CropRatio: CGFloat, CaseIterable, Identifiable {
    case square = 1, portrait = 0.8, landscape = 1.7777, story = 0.5625
    var id: CGFloat { rawValue }
    var title: String {
        switch self {
        case .square: "1:1"
        case .portrait: "4:5"
        case .landscape: "16:9"
        case .story: "9:16"
        }
    }
}

private struct CarouselExtra: Identifiable {
    let id = UUID()
    var image: UIImage?
    var videoURL: URL?
}

struct ComposerView: View {
    let draft: ComposeDraft
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @State private var caption: String
    @State private var visibility: String
    @State private var allowDownload = false
    @State private var publishing = false
    @State private var error: String?
    @State private var player: AVPlayer?
    @State private var showOnProfile = true
    @State private var framing: MediaFraming = .original
    @State private var cropRatio: CropRatio = .portrait
    @State private var cropOffset: CGSize = .zero
    @State private var dragStart: CGSize = .zero
    @State private var videoAspect: CGFloat?
    @State private var previewSize: CGSize = .zero
    @State private var extras: [CarouselExtra] = []
    @State private var carouselItems: [PhotosPickerItem] = []
    @State private var showCarouselPicker = false
    @State private var savingDraft = false
    @State private var mentionSuggestions: [Profile] = []
    @State private var selectedMentionProfiles: [String: UUID] = [:]
    @State private var selectedMentionProfileDetails: [UUID: Profile] = [:]
    @State private var photoTags: [PostPhotoTag] = []
    @State private var pendingPhotoTag: UUID?

    init(draft: ComposeDraft, visibility: String, hashtags: String, onDone: @escaping () -> Void) {
        self.draft = draft
        self.onDone = onDone
        let tags = hashtags.split(separator: " ").map { $0.hasPrefix("#") ? String($0) : "#\($0)" }.joined(separator: " ")
        let initial = draft.initialCaption.flatMap { $0.isEmpty ? nil : $0 }
        _caption = State(initialValue: initial ?? (tags.isEmpty ? "" : " " + tags))
        _visibility = State(initialValue: visibility)
    }

    private var title: String {
        switch draft.kind {
        case .photo: "Nouvelle photo"
        case .video: "Nouvelle vidéo"
        case .story: "Nouvelle story"
        case .text: "Nouveau texte"
        }
    }

    private var canPublish: Bool {
        draft.kind == .story || draft.kind != .text || !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack {
            Nova.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    preview
                    if draft.kind != .story {
                        captionEditor
                        if !mentionSuggestions.isEmpty {
                            mentionSuggestionsView
                        }
                        let tags = extractHashtags(caption)
                        let mentions = extractMentions(caption)
                        if !tags.isEmpty || !mentions.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(tags, id: \.self) { chip("#\($0)") }
                                    ForEach(mentions, id: \.self) { chip("@\($0)") }
                                }
                            }
                        }
                        if draft.kind == .photo { photoTaggingSection }
                        if draft.kind == .photo || draft.kind == .video { framingPicker }
                        Picker("Visibilité", selection: $visibility) {
                            Label("Public", systemImage: "globe").tag("public")
                            Label("Amis", systemImage: "person.2.fill").tag("friends")
                            Label("Privé", systemImage: "lock.fill").tag("private")
                        }
                        .pickerStyle(.segmented)
                        Toggle(isOn: $showOnProfile) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Afficher aussi sur mon profil").foregroundStyle(.white)
                                Text("La publication apparaît toujours sur l'accueil de son audience. Modifiable ensuite.").font(.caption).foregroundStyle(Nova.secondary)
                            }
                        }
                        .tint(Nova.cyan)
                        .padding(14)
                        .glass(18)
                        if draft.kind != .text {
                            Toggle(isOn: $allowDownload) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Autoriser le téléchargement").foregroundStyle(.white)
                                    Text("Les autres pourront l'enregistrer dans leurs Photos.").font(.caption).foregroundStyle(Nova.secondary)
                                }
                            }
                            .tint(Nova.violet)
                            .padding(14)
                            .glass(18)
                        }
                        if draft.kind != .story { carouselSection }
                        if visibility == "friends" {
                            Text("Visible uniquement par vos amis (abonnements mutuels). Les photos et vidéos sont stockées en privé et ne s'ouvrent qu'à travers l'app.")
                                .font(.footnote).foregroundStyle(Nova.secondary)
                        } else if visibility == "close_friends" {
                            Text("Visible uniquement par vos amis proches.")
                                .font(.footnote).foregroundStyle(Nova.secondary)
                        } else if visibility == "private" {
                            Text("Visible par vous seul·e. Une publication privée ne peut pas être partagée.")
                                .font(.footnote).foregroundStyle(Nova.secondary)
                        }
                    } else {
                        Text("Votre story sera visible 24 heures.").font(.subheadline).foregroundStyle(Nova.secondary)
                    }
                    if draft.kind != .story {
                        Button { saveDraft() } label: {
                            HStack { Image(systemName: "tray.and.arrow.down.fill"); Text(savingDraft ? "Enregistrement…" : "Enregistrer comme brouillon") }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity).padding(.vertical, 12).glass(18)
                        }
                        .buttonStyle(PressableStyle()).disabled(savingDraft)
                    }
                    if let error { ErrorBanner(message: error) }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .safeAreaInset(edge: .bottom) {
            GradientButton(title: draft.kind == .story ? "Partager la story" : "Publier", loading: publishing, enabled: canPublish, action: publish)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Nova.bg.opacity(0.9))
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .navigationBarBackButtonHidden(publishing)
        .photosPicker(isPresented: $showCarouselPicker, selection: $carouselItems, maxSelectionCount: 10, matching: .any(of: [.images, .videos]), preferredItemEncoding: .compatible)
        .onChange(of: carouselItems) { _, items in loadCarousel(items) }
        .task(id: mentionQuery) { await refreshMentionSuggestions() }
    }

    private var carouselSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Carrousel (photos/vidéos)").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Spacer()
                Text("\(1 + extras.count)/10").font(.caption).foregroundStyle(Nova.secondary)
            }
            if !extras.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(extras) { ex in
                            ZStack(alignment: .topTrailing) {
                                Group {
                                    if let img = ex.image { Image(uiImage: img).resizable().scaledToFill() }
                                    else { ZStack { Color.black; Image(systemName: "video.fill").foregroundStyle(.white) } }
                                }
                                .frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                Button { extras.removeAll { $0.id == ex.id } } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.white).background(Color.black.opacity(0.5), in: Circle())
                                }.accessibilityLabel("Retirer cet élément")
                            }
                        }
                    }
                }
            }
            Button { showCarouselPicker = true } label: {
                Label("Ajouter des photos/vidéos (max 10)", systemImage: "photo.on.rectangle.angled")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan)
            }
            .disabled(1 + extras.count >= 10)
            Text("Ajoutez jusqu'à 9 éléments supplémentaires : ils formeront un carrousel défilable avec le média principal.").font(.caption).foregroundStyle(Nova.secondary)
        }
        .padding(14).glass(18)
    }

    private func loadCarousel(_ items: [PhotosPickerItem]) {
        let picked = items; carouselItems = []
        guard !picked.isEmpty else { return }
        Task {
            for item in picked {
                guard 1 + extras.count < 10 else { break }
                if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }), let v = try? await item.loadTransferable(type: PickedVideo.self) {
                    extras.append(CarouselExtra(videoURL: v.url))
                } else if let img = try? await item.loadUIImage() {
                    extras.append(CarouselExtra(image: img))
                }
            }
        }
    }

    private func saveDraft() {
        savingDraft = true; error = nil
        let kind: String = switch draft.kind { case .photo: "photo"; case .video: "video"; case .story: "text"; case .text: "text" }
        Task {
            do {
                try await API.saveDraftFull(caption: caption.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind)
                toast.show("Brouillon enregistré.")
                dismiss()
            } catch { self.error = friendlyMessage(error) }
            savingDraft = false
        }
    }

    @ViewBuilder
    private var preview: some View {
        switch draft.kind {
        case .story:
            if let image = draft.image {
                Image(uiImage: image)
                    .resizable().scaledToFit()
                    .frame(maxWidth: .infinity)
                    .frame(height: 460)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.12)))
            }
        case .photo:
            if let image = draft.image { photoPreview(image) }
        case .video:
            if let url = draft.videoURL {
                VideoPlayer(player: player)
                    .aspectRatio(previewAspect(videoAspect), contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .onAppear {
                        if player == nil {
                            let p = AVPlayer(url: url)
                            player = p
                            MediaAudio.register(p)
                        }
                    }
                    .onDisappear { MediaAudio.stopPlayer(player); player = nil }
                    .task { videoAspect = await Self.videoAspect(url) }
            }
        case .text:
            EmptyView()
        }
    }

    /// Shape of the preview = shape of the post in the feed (same clamping as the card).
    private func previewAspect(_ natural: CGFloat?) -> CGFloat {
        switch framing {
        case .fit, .fill: return 0.8
        case .crop: return cropRatio.rawValue
        case .original:
            guard let a = natural, a > 0 else { return 0.8 }
            return min(max(a, 0.56), 1.91)
        }
    }

    private func photoPreview(_ image: UIImage) -> some View {
        let natural = image.size.height > 0 ? image.size.width / image.size.height : 1
        let ratio = previewAspect(natural)
        return GeometryReader { geo in
            let frame = geo.size
            ZStack {
                Color.black
                if framing == .crop {
                    let s = max(frame.width / image.size.width, frame.height / image.size.height)
                    let shown = CGSize(width: image.size.width * s, height: image.size.height * s)
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: shown.width, height: shown.height)
                        .offset(cropOffset)
                        .gesture(DragGesture()
                            .onChanged { v in
                                cropOffset = clamp(CGSize(width: dragStart.width + v.translation.width, height: dragStart.height + v.translation.height), shown: shown, frame: frame)
                            }
                            .onEnded { _ in dragStart = cropOffset })
                    cropGrid
                } else {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: framing == .fill ? .fill : .fit)
                        .frame(width: frame.width, height: frame.height)
                }
            }
            .frame(width: frame.width, height: frame.height)
            .clipped()
            .overlay {
                GeometryReader { tagArea in
                    ZStack {
                        ForEach(photoTags) { tag in
                            if let profile = selectedMentionProfileDetails[tag.profileId],
                               let point = PhotoTagPlacement.point(
                                x: tag.x, y: tag.y,
                                mediaAspect: framing == .crop ? Double(cropRatio.rawValue) : Double(natural),
                                frame: tagArea.size, fill: framing == .fill) {
                                Button { pendingPhotoTag = tag.profileId } label: {
                                    Text("@\(profile.username)")
                                        .font(.caption.weight(.bold)).foregroundStyle(.white)
                                        .padding(.horizontal, 9).padding(.vertical, 6)
                                        .background(.black.opacity(0.72), in: Capsule())
                                        .overlay(Capsule().strokeBorder(.white.opacity(0.75), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .position(point)
                            }
                        }
                        if let pendingPhotoTag {
                            Color.clear.contentShape(Rectangle())
                                .onTapGesture(coordinateSpace: .local) { point in
                                    guard let coordinates = PhotoTagPlacement.coordinates(
                                        at: point,
                                        mediaAspect: framing == .crop ? Double(cropRatio.rawValue) : Double(natural),
                                        frame: tagArea.size, fill: framing == .fill) else { return }
                                    placePhotoTag(pendingPhotoTag, x: coordinates.x, y: coordinates.y)
                                }
                        }
                    }
                }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { previewSize = $0 }
        .aspectRatio(ratio, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: 520)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: framing)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: cropRatio)
    }

    private var photoTaggingSection: some View {
        let candidates = selectedMentionProfileDetails.values.sorted { $0.username.localizedCaseInsensitiveCompare($1.username) == .orderedAscending }
        return VStack(alignment: .leading, spacing: 10) {
            Label("Marquer sur la photo", systemImage: "person.crop.circle.badge.plus")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            Text("Sélectionnez un profil avec @ dans la légende, puis touchez sa position sur la photo. Les Stories ne sont pas concernées.")
                .font(.caption).foregroundStyle(Nova.secondary)
            if candidates.isEmpty {
                Text("Aucun profil sélectionné pour le moment.")
                    .font(.caption).foregroundStyle(Nova.secondary)
            } else {
                ForEach(candidates) { profile in
                    HStack(spacing: 8) {
                        Button {
                            pendingPhotoTag = profile.id
                        } label: {
                            HStack(spacing: 8) {
                                Avatar(url: profile.avatarURL, name: profile.name, size: 28)
                                Text("@\(profile.username)").font(.caption.weight(.semibold))
                                Spacer()
                                if photoTags.contains(where: { $0.profileId == profile.id }) {
                                    Text("Placé").font(.caption2.weight(.bold)).foregroundStyle(Nova.mint)
                                } else {
                                    Image(systemName: "hand.tap").foregroundStyle(Nova.cyan)
                                }
                            }
                            .foregroundStyle(.white).padding(8)
                            .background(pendingPhotoTag == profile.id ? Nova.cyan.opacity(0.18) : Color.white.opacity(0.06), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        if photoTags.contains(where: { $0.profileId == profile.id }) {
                            Button {
                                photoTags.removeAll { $0.profileId == profile.id }
                                if pendingPhotoTag == profile.id { pendingPhotoTag = nil }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(Nova.secondary)
                            }
                            .accessibilityLabel("Retirer le marquage de @\(profile.username)")
                        }
                    }
                }
            }
            if pendingPhotoTag != nil {
                Label("Touchez la photo pour placer le nom.", systemImage: "hand.tap")
                    .font(.caption.weight(.semibold)).foregroundStyle(Nova.cyan)
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func placePhotoTag(_ profileId: UUID, x: Double, y: Double) {
        guard (0...1).contains(x), (0...1).contains(y) else { return }
        let tag = PostPhotoTag(profileId: profileId, x: x, y: y)
        photoTags.removeAll { $0.profileId == profileId }
        photoTags.append(tag)
        pendingPhotoTag = nil
    }

    private var cropGrid: some View {
        GeometryReader { g in
            Path { p in
                for i in 1...2 {
                    let x = g.size.width * CGFloat(i) / 3, y = g.size.height * CGFloat(i) / 3
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: g.size.height))
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: g.size.width, y: y))
                }
            }
            .stroke(.white.opacity(0.35), lineWidth: 0.7)
        }
        .allowsHitTesting(false)
    }

    private func clamp(_ o: CGSize, shown: CGSize, frame: CGSize) -> CGSize {
        let mx = max(0, (shown.width - frame.width) / 2), my = max(0, (shown.height - frame.height) / 2)
        return CGSize(width: min(max(o.width, -mx), mx), height: min(max(o.height, -my), my))
    }

    private var framingPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Cadrage").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            Picker("Cadrage", selection: $framing) {
                ForEach(MediaFraming.allCases.filter { draft.kind == .photo || $0 != .crop }) { f in
                    Text(f.title).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: framing) { _, _ in cropOffset = .zero; dragStart = .zero; Haptics.soft() }
            if framing == .crop {
                HStack(spacing: 8) {
                    ForEach(CropRatio.allCases) { r in
                        Button {
                            cropRatio = r; cropOffset = .zero; dragStart = .zero
                        } label: {
                            Text(r.title).font(.caption.weight(.bold))
                                .foregroundStyle(cropRatio == r ? Nova.bg : .white)
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .background(cropRatio == r ? AnyShapeStyle(Nova.cyan) : AnyShapeStyle(Color.white.opacity(0.08)), in: Capsule())
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
            }
            Text(framing.hint).font(.caption).foregroundStyle(Nova.secondary)
        }
        .padding(14)
        .glass(18)
    }

    /// Cuts the chosen zone out of the photo (what you see in the crop frame is what is uploaded).
    private func croppedImage(_ image: UIImage) -> UIImage {
        let frame = previewSize.width > 0 ? previewSize : CGSize(width: 360, height: 360 / cropRatio.rawValue)
        let s = max(frame.width / image.size.width, frame.height / image.size.height)
        let shown = CGSize(width: image.size.width * s, height: image.size.height * s)
        let o = clamp(cropOffset, shown: shown, frame: frame)
        let x0 = ((shown.width - frame.width) / 2 - o.width) / s
        let y0 = ((shown.height - frame.height) / 2 - o.height) / s
        let out = CGSize(width: frame.width / s, height: frame.height / s)
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: out, format: format).image { _ in
            image.draw(at: CGPoint(x: -x0, y: -y0))
        }
    }

    nonisolated static func videoAspect(_ url: URL) async -> CGFloat? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) else { return nil }
        let r = CGRect(origin: .zero, size: size).applying(transform)
        return r.height > 0 ? abs(r.width) / abs(r.height) : nil
    }

    private var captionEditor: some View {
        ZStack(alignment: .topLeading) {
            if caption.isEmpty {
                Text(draft.kind == .text ? "Quoi de neuf ?" : "Écrivez une légende… #hashtags @mentions")
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.horizontal, 18).padding(.vertical, 18)
            }
            TextEditor(text: $caption)
                .scrollContentBackground(.hidden)
                .foregroundStyle(.white)
                .font(.system(size: draft.kind == .text ? 22 : 17, weight: draft.kind == .text ? .semibold : .regular))
                .frame(minHeight: draft.kind == .text ? 220 : 120)
                .padding(10)
        }
        .glass(20)
    }

    private var mentionTokenRange: Range<String.Index>? {
        guard draft.kind != .story, let at = caption.lastIndex(of: "@") else { return nil }
        let suffix = caption[caption.index(after: at)..<caption.endIndex]
        guard suffix.allSatisfy(isMentionCharacter) else { return nil }
        if at > caption.startIndex {
            let previous = caption[caption.index(before: at)]
            guard previous.isWhitespace || "([{\"'".contains(previous) else { return nil }
        }
        return at..<caption.endIndex
    }

    private var mentionQuery: String? {
        guard let range = mentionTokenRange else { return nil }
        return String(caption[range].dropFirst())
    }

    private func isMentionCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_" || character == "."
    }

    private var mentionSuggestionsView: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(mentionSuggestions) { profile in
                Button { insertMention(profile) } label: {
                    HStack(spacing: 10) {
                        Avatar(url: profile.avatarURL, name: profile.name, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("@\(profile.username)").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            Text(profile.name).font(.caption).foregroundStyle(Nova.secondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.turn.down.left").font(.caption.weight(.bold)).foregroundStyle(Nova.cyan)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func refreshMentionSuggestions() async {
        guard draft.kind != .story, let query = mentionQuery, !query.isEmpty else {
            mentionSuggestions = []
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let profiles = try await API.searchProfiles(query)
            guard !Task.isCancelled else { return }
            let needle = query.lowercased()
            mentionSuggestions = Array(profiles.filter { profile in
                guard profile.id != session.userId else { return false }
                let names = [profile.username, profile.name, profile.firstName ?? "", profile.lastName ?? ""]
                return names.contains { $0.localizedCaseInsensitiveContains(needle) }
            }.prefix(6))
        } catch {
            if !Task.isCancelled { mentionSuggestions = [] }
        }
    }

    private func insertMention(_ profile: Profile) {
        guard let range = mentionTokenRange else { return }
        caption.replaceSubrange(range, with: "@\(profile.username) ")
        selectedMentionProfiles[profile.username.lowercased()] = profile.id
        selectedMentionProfileDetails[profile.id] = profile
        mentionSuggestions = []
    }

    private func selectedMentions(in text: String) -> [ResolvedMention] {
        MentionSelection.resolve(text, selectedProfiles: selectedMentionProfiles)
    }

    private func chip(_ text: String) -> some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(Nova.cyan)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Nova.cyan.opacity(0.12), in: Capsule())
    }

    private func publish() {
        guard let uid = session.userId else { return }
        MediaAudio.stopPlayer(player); player = nil
        error = nil
        publishing = true
        Task {
            var publishStage = "validation"
            do {
                let text = caption.trimmingCharacters(in: .whitespacesAndNewlines)
                switch draft.kind {
                case .story:
                    guard let image = draft.image else { throw NovaError("Aucune image sélectionnée.") }
                    publishStage = "story_media_upload"
                    let up = try await MediaService.uploadImage(image, isPrivate: true)
                    do {
                        publishStage = "story_row_insert"
                        try await API.addStory(StoryInsert(userId: uid, mediaPath: up.path, mediaBucket: up.bucket, kind: "photo", visibility: visibility))
                    } catch {
                        await MediaService.remove(MediaRef(bucket: up.bucket, path: up.path, publicURL: nil))
                        throw error
                    }
                case .photo:
                    guard var image = draft.image else { throw NovaError("Aucune image sélectionnée.") }
                    if framing == .crop { image = croppedImage(image) }
                    publishStage = "post_photo_upload"
                    let up = try await MediaService.uploadImage(image, isPrivate: true)
                    let aspect = image.size.height > 0 ? Double(image.size.width / image.size.height) : nil
                    publishStage = "post_photo_row_insert"
                    let pid = try await insert(uid: uid, kind: "photo", text: text, media: up, aspect: aspect)
                    publishStage = "post_photo_carousel_insert"
                    try await addCarousel(postId: pid, primary: up, primaryKind: "photo")
                case .video:
                    guard let url = draft.videoURL else { throw NovaError("Aucune vidéo sélectionnée.") }
                    publishStage = "post_video_upload"
                    let up = try await MediaService.uploadVideo(at: url, isPrivate: true)
                    let aspect = await Self.videoAspect(url).map(Double.init)
                    publishStage = "post_video_row_insert"
                    let pid = try await insert(uid: uid, kind: "video", text: text, media: up, aspect: aspect)
                    publishStage = "post_video_carousel_insert"
                    try await addCarousel(postId: pid, primary: up, primaryKind: "video")
                case .text:
                    if let first = extras.first {
                        // Brouillon repris (texte) avec médias ajoutés via le carrousel.
                        let up: MediaService.Uploaded; let k: String; let asp: Double?
                        publishStage = "carousel_primary_upload"
                        if let img = first.image { up = try await MediaService.uploadImage(img, isPrivate: true); k = "photo"; asp = img.size.height > 0 ? Double(img.size.width / img.size.height) : nil }
                        else if let vurl = first.videoURL { up = try await MediaService.uploadVideo(at: vurl, isPrivate: true); k = "video"; asp = await Self.videoAspect(vurl).map(Double.init) }
                        else { throw NovaError("Média illisible.") }
                        publishStage = "carousel_post_insert"
                        let pid = try await insert(uid: uid, kind: k, text: text, media: up, aspect: asp)
                        publishStage = "carousel_media_insert"
                        try await addCarousel(postId: pid, primary: up, primaryKind: k, skipFirstExtra: true)
                    } else {
                        publishStage = "text_post_insert"
                        _ = try await insert(uid: uid, kind: "text", text: text, media: nil)
                    }
                }
                if let did = draft.draftId { try? await API.deleteDraft(did) }
                NotificationCenter.default.post(name: .novaContentPublished, object: nil)
                toast.show(draft.kind == .story ? "Story publiée pour 24 h." : "Publication en ligne !")
                onDone()
            } catch {
                print("[NovaMeet] publish failed: \(PublishFailureDiagnostic.summary(stage: publishStage, error: error))")
                Haptics.error()
                self.error = friendlyMessage(error)
            }
            publishing = false
        }
    }

    /// Uploads extra carousel items then inserts every item (primary at position 0) into post_media.
    private func addCarousel(postId: UUID, primary: MediaService.Uploaded, primaryKind: String, skipFirstExtra: Bool = false) async throws {
        guard !extras.isEmpty else { return }
        var items: [PostMediaInsert] = [PostMediaInsert(postId: postId, position: 0, kind: primaryKind, mediaUrl: primary.publicURL, mediaPath: primary.path, mediaBucket: primary.bucket)]
        let rest = skipFirstExtra ? Array(extras.dropFirst()) : extras
        for (i, ex) in rest.enumerated() {
            let up: MediaService.Uploaded; let k: String
            if let img = ex.image { up = try await MediaService.uploadImage(img, isPrivate: true); k = "photo" }
            else if let vurl = ex.videoURL { up = try await MediaService.uploadVideo(at: vurl, isPrivate: true); k = "video" }
            else { continue }
            items.append(PostMediaInsert(postId: postId, position: i + 1, kind: k, mediaUrl: up.publicURL, mediaPath: up.path, mediaBucket: up.bucket))
        }
        try await API.addPostMedia(items)
    }

    @discardableResult
    private func insert(uid: UUID, kind: String, text: String, media: MediaService.Uploaded?, aspect: Double? = nil) async throws -> UUID {
        do {
            return try await createPost(uid: uid, kind: kind, text: text, media: media, aspect: aspect)
        } catch {
            if let media { await MediaService.remove(MediaRef(bucket: media.bucket, path: media.path, publicURL: nil)) }
            throw error
        }
    }

    @discardableResult
    private func createPost(uid: UUID, kind: String, text: String, media: MediaService.Uploaded?, aspect: Double?) async throws -> UUID {
        let resolvedMentions = selectedMentions(in: text)
        let photoTaggedIds = kind == "photo" ? photoTags.map(\.profileId) : []
        let allSelectedIds = Array(Set(resolvedMentions.map(\.profileId) + photoTaggedIds)).sorted { $0.uuidString < $1.uuidString }
        let photoTaggedNames = photoTaggedIds.compactMap { selectedMentionProfileDetails[$0]?.username }
        let allSelectedNames = Array(Set(resolvedMentions.map(\.username) + photoTaggedNames)).sorted()
        return try await API.createPost(PostInsert(
            userId: uid,
            kind: kind,
            caption: text,
            mediaUrl: media?.publicURL,
            mediaPath: media?.path,
            mediaBucket: media?.bucket ?? Supa.mediaBucket,
            hashtags: extractHashtags(text),
            taggedUsernames: allSelectedNames,
            taggedProfileIds: allSelectedIds,
            visibility: visibility,
            allowDownload: kind == "text" ? false : allowDownload,
            showOnProfile: showOnProfile,
            // A cropped photo is published as its own (new) original shape.
            mediaFit: framing == .crop ? "original" : framing.rawValue,
            mediaAspect: aspect.map { min(max($0, 0.2), 5) },
            photoTags: PostPhotoTagTextArray(tags: kind == "photo" ? photoTags : [])
        ))
    }
}
