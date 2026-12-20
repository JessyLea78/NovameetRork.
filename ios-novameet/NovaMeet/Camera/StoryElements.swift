import SwiftUI
import UIKit
import CoreLocation
import MapKit

// MARK: - Model

enum StoryTextStyle: String, CaseIterable, Identifiable {
    case classic, neon, bubble, typewriter
    var id: String { rawValue }
    var title: String {
        switch self {
        case .classic: "Classique"
        case .neon: "Néon"
        case .bubble: "Bulle"
        case .typewriter: "Machine"
        }
    }
}

/// Colours offered for text and stickers, taken from the NovaMeet palette.
let storyColors: [Color] = [.white, Nova.cyan, Nova.pink, Nova.violet, Nova.amber, Nova.mint, Nova.blue, .black]

struct StoryElement: Identifiable, Equatable {
    enum Kind: Equatable {
        case text(String, StoryTextStyle, Int)
        case emoji(String)
        case date(Date)
        case mention(String)
        case place(String)
        /// Music sticker: shows the title of the track playing with the story.
        case music(String)
    }
    let id = UUID()
    var kind: Kind
    /// Centre in the canvas, normalised 0…1.
    var center = CGPoint(x: 0.5, y: 0.42)
    var scale: CGFloat = 1
    var rotation: Angle = .zero

    var accessibilityName: String {
        switch kind {
        case .text(let s, _, _): "Texte \(s)"
        case .emoji(let e): "Autocollant \(e)"
        case .date: "Date"
        case .mention(let u): "Mention @\(u)"
        case .place(let p): "Lieu \(p)"
        case .music(let t): "Musique \(t)"
        }
    }
}

// MARK: - Rendering (shared by the live canvas and the flattened export)

struct StoryElementContent: View {
    let element: StoryElement
    /// Canvas width / 375, so the same element looks identical at any render size.
    let unit: CGFloat

    var body: some View {
        switch element.kind {
        case .text(let s, let style, let colorIndex):
            textView(s, style: style, color: storyColors[min(max(colorIndex, 0), storyColors.count - 1)])
        case .emoji(let e):
            Text(e).font(.system(size: 72 * unit))
        case .date(let d):
            pill {
                VStack(spacing: 0) {
                    Text(d.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "fr_FR"))).uppercased())
                        .font(.system(size: 11 * unit, weight: .heavy)).tracking(1.5 * unit)
                        .foregroundStyle(Nova.cyan)
                    Text(d.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "fr_FR"))))
                        .font(.system(size: 22 * unit, weight: .black))
                        .foregroundStyle(.white)
                }
            }
        case .mention(let u):
            pill {
                Text("@" + u)
                    .font(.system(size: 20 * unit, weight: .heavy))
                    .foregroundStyle(LinearGradient(colors: [Nova.cyan, Nova.pink], startPoint: .leading, endPoint: .trailing))
            }
        case .place(let p):
            pill {
                HStack(spacing: 6 * unit) {
                    Image(systemName: "mappin.circle.fill").foregroundStyle(Nova.pink)
                    Text(p).foregroundStyle(.white)
                }
                .font(.system(size: 19 * unit, weight: .heavy))
            }
        case .music(let t):
            pill {
                HStack(spacing: 8 * unit) {
                    HStack(alignment: .bottom, spacing: 2.5 * unit) {
                        ForEach([0.55, 1.0, 0.7, 0.9], id: \.self) { h in
                            Capsule().fill(Nova.cyan).frame(width: 3.5 * unit, height: 18 * unit * h)
                        }
                    }
                    .frame(height: 18 * unit, alignment: .bottom)
                    Text(t).lineLimit(1).foregroundStyle(.white)
                        .frame(maxWidth: 220 * unit)
                }
                .font(.system(size: 17 * unit, weight: .heavy))
            }
        }
    }

    private func pill<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .padding(.horizontal, 14 * unit).padding(.vertical, 9 * unit)
            .background(Color(red: 0.063, green: 0.082, blue: 0.157).opacity(0.88), in: RoundedRectangle(cornerRadius: 14 * unit, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14 * unit, style: .continuous).strokeBorder(Nova.cyan.opacity(0.6), lineWidth: 1.5 * unit))
            .shadow(color: Nova.cyan.opacity(0.35), radius: 8 * unit)
    }

    @ViewBuilder
    private func textView(_ s: String, style: StoryTextStyle, color: Color) -> some View {
        let base = Text(s).multilineTextAlignment(.center)
        switch style {
        case .classic:
            base.font(.system(size: 30 * unit, weight: .bold))
                .foregroundStyle(color)
                .shadow(color: .black.opacity(0.55), radius: 3 * unit, y: 1 * unit)
                .frame(maxWidth: 320 * unit)
        case .neon:
            base.font(.system(size: 32 * unit, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: color, radius: 4 * unit)
                .shadow(color: color, radius: 12 * unit)
                .shadow(color: color.opacity(0.8), radius: 22 * unit)
                .frame(maxWidth: 320 * unit)
        case .bubble:
            base.font(.system(size: 26 * unit, weight: .bold, design: .rounded))
                .foregroundStyle(color == .white || color == Nova.amber || color == Nova.mint || color == Nova.cyan ? Color.black : Color.white)
                .padding(.horizontal, 14 * unit).padding(.vertical, 8 * unit)
                .background(color, in: RoundedRectangle(cornerRadius: 14 * unit, style: .continuous))
                .frame(maxWidth: 320 * unit)
        case .typewriter:
            base.font(.system(size: 24 * unit, weight: .semibold, design: .monospaced))
                .foregroundStyle(color)
                .padding(.horizontal, 10 * unit).padding(.vertical, 6 * unit)
                .background(Color.black.opacity(0.6))
                .frame(maxWidth: 320 * unit)
        }
    }
}

@MainActor
enum StoryOverlayRenderer {
    /// Flattens elements into a transparent image of `pixelSize`, laid out exactly as on the `canvas`.
    static func render(_ elements: [StoryElement], canvas: CGSize, pixelSize: CGSize) -> UIImage? {
        guard !elements.isEmpty, canvas.width > 0, canvas.height > 0 else { return nil }
        let unit = canvas.width / 375
        let content = ZStack {
            Color.clear
            ForEach(elements) { el in
                StoryElementContent(element: el, unit: unit)
                    .scaleEffect(el.scale)
                    .rotationEffect(el.rotation)
                    .position(x: el.center.x * canvas.width, y: el.center.y * canvas.height)
            }
        }
        .frame(width: canvas.width, height: canvas.height)
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: content)
        renderer.scale = pixelSize.width / canvas.width
        renderer.isOpaque = false
        return renderer.uiImage
    }
}

// MARK: - Interactive element

struct EditableStoryElement: View {
    @Binding var element: StoryElement
    let canvas: CGSize
    var onDragging: (CGPoint?) -> Void
    var onDrop: (CGPoint) -> Void
    var onTap: () -> Void
    var onDelete: () -> Void

    @GestureState private var drag: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var twist: Angle = .zero

    var body: some View {
        StoryElementContent(element: element, unit: canvas.width / 375)
            .scaleEffect(element.scale * pinch)
            .rotationEffect(element.rotation + twist)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named("storyCanvas"))
                    .updating($drag) { v, s, _ in s = v.translation }
                    .onChanged { v in onDragging(normalized(v.location)) }
                    .onEnded { v in
                        element.center = CGPoint(
                            x: min(max(element.center.x + v.translation.width / canvas.width, 0.03), 0.97),
                            y: min(max(element.center.y + v.translation.height / canvas.height, 0.03), 0.97))
                        onDragging(nil)
                        onDrop(normalized(v.location))
                    }
                    .simultaneously(with:
                        MagnifyGesture()
                            .updating($pinch) { v, s, _ in s = v.magnification }
                            .onEnded { v in element.scale = min(max(element.scale * v.magnification, 0.35), 5) }
                        .simultaneously(with:
                            RotateGesture()
                                .updating($twist) { v, s, _ in s = v.rotation }
                                .onEnded { v in element.rotation += v.rotation }
                        )
                    )
            )
            .position(x: element.center.x * canvas.width + drag.width,
                      y: element.center.y * canvas.height + drag.height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(element.accessibilityName)
            .accessibilityAction(named: "Supprimer", onDelete)
    }

    private func normalized(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x / max(canvas.width, 1), y: p.y / max(canvas.height, 1))
    }
}

// MARK: - Text editor

struct StoryTextEditor: View {
    @Binding var text: String
    @Binding var style: StoryTextStyle
    @Binding var colorIndex: Int
    var onDone: () -> Void
    var onDelete: (() -> Void)?
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
                .onTapGesture { onDone() }
            VStack(spacing: 16) {
                HStack {
                    if let onDelete {
                        Button(role: .destructive, action: onDelete) {
                            Image(systemName: "trash").font(.system(size: 16, weight: .bold)).foregroundStyle(Nova.danger)
                                .frame(width: 44, height: 44).background(.black.opacity(0.5), in: Circle())
                        }
                        .accessibilityLabel("Supprimer le texte")
                    }
                    Spacer()
                    Button {
                        let all = StoryTextStyle.allCases
                        style = all[((all.firstIndex(of: style) ?? 0) + 1) % all.count]
                        Haptics.tap()
                    } label: {
                        Text(style.title).font(.subheadline.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(height: 44)
                            .background(.black.opacity(0.5), in: Capsule())
                            .overlay(Capsule().strokeBorder(Nova.cyan.opacity(0.6), lineWidth: 1))
                    }
                    .accessibilityLabel("Style du texte : \(style.title)")
                    Spacer()
                    Button("Terminé", action: onDone)
                        .font(.headline).foregroundStyle(Nova.cyan)
                        .frame(height: 44)
                }
                .padding(.horizontal, 16)
                Spacer()
                TextField("Votre texte", text: $text, axis: .vertical)
                    .lineLimit(1...6)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(storyColors[colorIndex] == .black ? .white : storyColors[colorIndex])
                    .tint(Nova.cyan)
                    .focused($focused)
                    .padding(.horizontal, 24)
                Spacer()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(storyColors.indices, id: \.self) { i in
                            Button {
                                colorIndex = i
                                Haptics.tap()
                            } label: {
                                Circle().fill(storyColors[i]).frame(width: 32, height: 32)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: colorIndex == i ? 3 : 1))
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Couleur \(i + 1)")
                            .accessibilityAddTraits(colorIndex == i ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 8)
            }
            .padding(.top, 8)
        }
        .onAppear { focused = true }
    }
}

// MARK: - Sticker picker

enum StickerChoice {
    case emoji(String), date, mention, place
}

struct StoryStickerSheet: View {
    var onPick: (StickerChoice) -> Void
    @Environment(\.dismiss) private var dismiss

    private let emojis = ["😍", "😂", "🔥", "💜", "✨", "😎", "🥳", "💯", "🌈", "⚡️", "🌙",
                          "🌸", "🍕", "☕️", "🎮", "🎧", "📸", "✈️", "🏖️", "⚽️", "🏀", "🎂", "🎁",
                          "👀", "🙌", "👏", "💪", "🤩", "🥰", "😜", "🤯", "🫶", "❤️‍🔥", "💎", "🚀"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 10) {
                        special("Date", "calendar") { onPick(.date) }
                        special("Mention", "at") { onPick(.mention) }
                        special("Lieu", "mappin.and.ellipse") { onPick(.place) }
                    }
                    Text("Autocollants").font(.subheadline.weight(.semibold)).foregroundStyle(Nova.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                        ForEach(emojis, id: \.self) { e in
                            Button { onPick(.emoji(e)) } label: {
                                Text(e).font(.system(size: 34)).frame(maxWidth: .infinity, minHeight: 52)
                                    .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .padding(16)
            }
            .background(Nova.bg)
            .navigationTitle("Ajouter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Nova.bg)
    }

    private func special(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 20, weight: .bold)).foregroundStyle(Nova.cyan)
                Text(title).font(.caption.weight(.bold)).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity).frame(height: 70)
            .glass(16)
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Mention

struct StoryMentionSheet: View {
    var onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Profile] = []
    @State private var loading = false

    var body: some View {
        NavigationStack {
            List {
                if loading { ProgressView().tint(Nova.cyan).frame(maxWidth: .infinity).listRowBackground(Color.clear) }
                ForEach(results) { p in
                    Button {
                        if !p.username.isEmpty { onPick(p.username) }
                    } label: {
                        HStack(spacing: 12) {
                            Avatar(url: p.avatarURL, name: p.name, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                Text("@" + p.username).font(.caption).foregroundStyle(Nova.secondary)
                            }
                        }
                    }
                    .listRowBackground(Nova.surface)
                }
                if !loading && results.isEmpty && query.count >= 2 {
                    Text("Aucun profil trouvé.").foregroundStyle(Nova.secondary).listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Nova.bg)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher un profil")
            .task(id: query) {
                let q = query.trimmingCharacters(in: .whitespaces)
                guard q.count >= 2 else { results = []; return }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                loading = true
                results = (try? await API.searchProfiles(q)) ?? []
                loading = false
            }
            .navigationTitle("Mentionner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
        .presentationBackground(Nova.bg)
    }
}

// MARK: - Place (city name only)

@Observable
final class CityLocator: NSObject, CLLocationManagerDelegate {
    var city: String?
    var locating = false
    var errorText: String?
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
    }

    func locate() {
        errorText = nil
        switch manager.authorizationStatus {
        case .denied, .restricted:
            errorText = "Localisation refusée. Autorisez-la dans Réglages ou recherchez une ville."
        case .notDetermined:
            locating = true
            manager.requestWhenInUseAuthorization()
        default:
            locating = true
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.locating else { return }
            switch self.manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways: self.manager.requestLocation()
            case .denied, .restricted:
                self.locating = false
                self.errorText = "Localisation refusée. Vous pouvez rechercher une ville."
            default: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in await self.resolve(loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.locating = false
            self.errorText = "Position introuvable pour le moment. Recherchez une ville."
        }
    }

    private func resolve(_ loc: CLLocation) async {
        defer { locating = false }
        // Only the city name is kept; the coordinates are discarded right after.
        let placemarks = try? await CLGeocoder().reverseGeocodeLocation(loc, preferredLocale: Locale(identifier: "fr_FR"))
        if let p = placemarks?.first, let name = p.locality ?? p.subAdministrativeArea ?? p.administrativeArea {
            city = name
        } else {
            errorText = "Ville introuvable. Recherchez-la manuellement."
        }
    }
}

struct StoryPlaceSheet: View {
    var onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var locator = CityLocator()
    @State private var query = ""
    @State private var results: [String] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { locator.locate() } label: {
                        HStack {
                            Label("Utiliser ma ville actuelle", systemImage: "location.fill").foregroundStyle(Nova.cyan)
                            Spacer()
                            if locator.locating { ProgressView().tint(Nova.cyan) }
                        }
                    }
                    .listRowBackground(Nova.surface)
                    if let err = locator.errorText {
                        Button { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } } label: {
                            Text(err).font(.footnote).foregroundStyle(Nova.danger)
                        }
                        .listRowBackground(Nova.surface)
                    }
                } footer: {
                    Text("Seul le nom de la ville apparaît sur la story. Votre position précise n'est jamais enregistrée ni publiée.")
                        .foregroundStyle(Nova.secondary)
                }
                if !results.isEmpty {
                    Section("Résultats") {
                        ForEach(results, id: \.self) { r in
                            Button { onPick(r) } label: {
                                Label(r, systemImage: "mappin.circle").foregroundStyle(.white)
                            }
                            .listRowBackground(Nova.surface)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Nova.bg)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher une ville")
            .task(id: query) { await search() }
            .onChange(of: locator.city) { _, c in if let c { onPick(c) } }
            .navigationTitle("Lieu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
        .presentationBackground(Nova.bg)
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { results = []; return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = q
        request.resultTypes = .address
        let response = try? await MKLocalSearch(request: request).start()
        var seen = Set<String>()
        var names: [String] = []
        for item in response?.mapItems ?? [] {
            let city = item.placemark.locality ?? item.name ?? ""
            let country = item.placemark.country.map { ", " + $0 } ?? ""
            let label = city + country
            if !city.isEmpty, seen.insert(label).inserted { names.append(label) }
        }
        results = names
    }
}
