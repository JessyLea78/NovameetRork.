import SwiftUI
import PhotosUI

enum ComposeKind: Hashable {
    case photo, video, story, text
}

struct ComposeDraft: Hashable {
    let kind: ComposeKind
    var image: UIImage?
    var videoURL: URL?
    var initialCaption: String? = nil
    var draftId: UUID? = nil
}

/// "Créer" menu: photo, video, story, text, visibility and hashtags.
struct CreateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toast
    @Environment(Router.self) private var router
    @State private var showStoryCamera = false
    /// Caméra utilisée depuis « Créer » pour une publication (photo ou vidéo), avec le même
    /// parcours éprouvé que les stories : bascule avant/arrière, flash, galerie, aperçu,
    /// recadrage, filtres et suppression avant publication.
    @State private var showPostCamera = false
    @State private var postCameraMode: CaptureMode = .photo
    @State private var visibility = "public"
    @State private var hashtags = ""
    @State private var path: [ComposeDraft] = []
    @State private var pickerKind: ComposeKind?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPicker = false
    @State private var loadingMedia = false
    @State private var error: String?
    @State private var drafts: [DraftRow] = []

    init(initialDraft: ComposeDraft? = nil) {
        _path = State(initialValue: initialDraft.map { [$0] } ?? [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                NovaBackground(intensity: 0.6)
                ScrollView {
                    VStack(spacing: 12) {
                        row("Prendre une photo", icon: "camera.fill", colors: [Nova.cyan, Nova.blue]) {
                            openPostCamera(.photo)
                        }
                        row("Filmer une vidéo", icon: "camera.badge.ellipsis", colors: [Nova.violet, Nova.blue]) {
                            openPostCamera(.video)
                        }
                        row("Choisir dans la galerie", icon: "photo.on.rectangle", colors: [Nova.blue, Nova.violet]) { pick(.photo) }
                        row("Publier une vidéo", icon: "video.fill", colors: [Nova.violet, Color(red: 0.8, green: 0.3, blue: 1)]) { pick(.video) }
                        row("Créer une story", icon: "plus.circle", colors: [Nova.cyan, Nova.violet]) { showStoryCamera = true }
                        row("Créer un texte", icon: "textformat", colors: [Nova.blue, Nova.violet]) { path.append(ComposeDraft(kind: .text)) }
                        row("Lancer un LIVE", icon: "dot.radiowaves.left.and.right", colors: [Nova.pink, Nova.violet]) {
                            dismiss()
                            router.tab = .home
                            router.home.append(.live)
                        }
                        .onAppear { MiniNovaCoach.shared.request(.live) }
                        if loadingMedia { ProgressView("Chargement du média…").tint(.white).foregroundStyle(Nova.secondary) }
                        if let error { ErrorBanner(message: error) }

                        if !drafts.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Brouillons").font(.headline).foregroundStyle(.white)
                                ForEach(drafts) { d in
                                    Button { resume(d) } label: {
                                        HStack {
                                            Image(systemName: "doc.text.fill").foregroundStyle(Nova.cyan)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text((d.caption ?? "").isEmpty ? "Sans texte" : d.caption!).lineLimit(2).foregroundStyle(.white)
                                                Text(d.updatedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Nova.secondary)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right").foregroundStyle(Nova.secondary)
                                        }
                                        .padding(12).glass(18)
                                    }
                                    .buttonStyle(PressableStyle())
                                }
                            }
                        }

                        Picker("Visibilité", selection: $visibility) {
                            Label("Public", systemImage: "globe").tag("public")
                            Label("Amis", systemImage: "person.2.fill").tag("friends")
                            Label("Amis proches", systemImage: "star.circle.fill").tag("close_friends")
                        }
                        .pickerStyle(.segmented)
                        .padding(.top, 18)

                        HStack(spacing: 10) {
                            Image(systemName: "number").foregroundStyle(Nova.secondary)
                            TextField("", text: $hashtags, prompt: Text("#nova #voyage").foregroundStyle(.white.opacity(0.4)))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .foregroundStyle(.white)
                            if !hashtags.isEmpty {
                                Button { hashtags = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Nova.secondary) }
                                    .accessibilityLabel("Effacer")
                            }
                        }
                        .padding(.horizontal, 16).frame(height: 52)
                        .glass(18)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Créer")
            .navigationBarTitleDisplayMode(.inline)
            .novaNavBar()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Fermer") { dismiss() } }
            }
            .navigationDestination(for: ComposeDraft.self) { draft in
                ComposerView(draft: draft, visibility: visibility, hashtags: hashtags) { MiniNova.trigger(.firstPost); dismiss() }
            }
        }
        .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: pickerKind == .video ? .videos : .images)
        .onChange(of: pickerItem) { _, item in
            guard let item, let kind = pickerKind else { return }
            pickerItem = nil
            load(item, kind: kind)
        }
        .fullScreenCover(isPresented: $showStoryCamera) {
            CameraCaptureView(initialMode: .photo, purpose: .story) { draft, visibility in
                let uid = session.userId
                let toast = toast
                Task { await StoryPublisher.shared.publish(draft, visibility: visibility ?? "public", userId: uid, toast: toast) }
                dismiss()
            }
        }
        .fullScreenCover(isPresented: $showPostCamera) {
            CameraCaptureView(initialMode: postCameraMode, purpose: .story) { draft, _ in
                showPostCamera = false
                switch draft {
                case .photo(let image):
                    path.append(ComposeDraft(kind: .photo, image: image))
                case .video(let url):
                    path.append(ComposeDraft(kind: .video, videoURL: url))
                case .audio:
                    toast.show("Un enregistrement audio ne peut pas être publié comme photo ou vidéo.", error: true)
                }
            }
        }
        .task { drafts = (try? await API.drafts()) ?? [] }
        .presentationDetents([.large])
        .presentationBackground(Nova.bg)
        .presentationDragIndicator(.visible)
        .miniNovaTip(.firstPost)
        .overlay { ToastOverlay() }
    }

    private func resume(_ d: DraftRow) {
        // post_drafts ne stocke que le texte : le brouillon reprend comme texte éditable
        // (les médias peuvent être ajoutés dans le composer via le carrousel).
        path.append(ComposeDraft(kind: .text, initialCaption: d.caption ?? "", draftId: d.id))
    }

    private func row(_ title: String, icon: String, colors: [Color], action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(title).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Nova.secondary)
            }
            .padding(12)
            .glass(22)
        }
        .buttonStyle(PressableStyle())
        .disabled(loadingMedia)
    }

    private func openPostCamera(_ mode: CaptureMode) {
        Haptics.tap()
        postCameraMode = mode
        showPostCamera = true
    }

    private func pick(_ kind: ComposeKind) {
        error = nil
        pickerKind = kind
        showPicker = true
    }

    private func load(_ item: PhotosPickerItem, kind: ComposeKind) {
        loadingMedia = true
        Task {
            do {
                if kind == .video {
                    guard let video = try await item.loadTransferable(type: PickedVideo.self) else { throw NovaError("Impossible de lire cette vidéo.") }
                    path.append(ComposeDraft(kind: .video, videoURL: video.url))
                } else {
                    let image = try await item.loadUIImage()
                    path.append(ComposeDraft(kind: kind, image: image))
                }
            } catch {
                self.error = friendlyMessage(error)
            }
            loadingMedia = false
        }
    }
}
