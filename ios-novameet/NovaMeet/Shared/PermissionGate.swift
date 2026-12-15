import SwiftUI
import AVFoundation
import Photos
import UserNotifications
import UIKit

/// The privacy-sensitive capabilities NovaMeet may ask the system for.
enum PermissionKind: CaseIterable, Equatable, Sendable {
    case camera
    case microphone
    case photos
    case notifications

    /// User-facing name (localized through Localizable.xcstrings).
    var titleKey: LocalizedStringKey {
        switch self {
        case .camera: return "Caméra"
        case .microphone: return "Microphone"
        case .photos: return "Photos et vidéos"
        case .notifications: return "Notifications"
        }
    }

    var icon: String {
        switch self {
        case .camera: return "camera.fill"
        case .microphone: return "mic.fill"
        case .photos: return "photo.on.rectangle.angled"
        case .notifications: return "bell.badge.fill"
        }
    }

    /// Why NovaMeet needs it, shown next to the permission and in the denied state.
    var explanationKey: LocalizedStringKey {
        switch self {
        case .camera:
            return "Pour prendre des photos et filmer des vidéos pour vos messages, vos stories et vos appels vidéo."
        case .microphone:
            return "Pour enregistrer des messages vocaux, le son de vos vidéos et parler pendant vos appels."
        case .photos:
            return "Pour choisir des photos et des vidéos de votre photothèque à publier ou envoyer, et enregistrer celles que vous téléchargez."
        case .notifications:
            return "Pour vous prévenir des nouveaux messages, des appels entrants et de l'activité sur vos publications."
        }
    }
}

/// Normalized authorization state for a `PermissionKind`.
enum PermissionState: Equatable, Sendable {
    case authorized
    case denied
    case notDetermined
    case limited

    /// True when the feature can be used (limited photo access still works for picking media).
    var isUsable: Bool { self == .authorized || self == .limited }

    var titleKey: LocalizedStringKey {
        switch self {
        case .authorized: return "Autorisée"
        case .denied: return "Refusée"
        case .notDetermined: return "Non demandée"
        case .limited: return "Accès limité"
        }
    }
}

/// Single entry point for every runtime permission: reads the *real* system
/// state and, at first use only, asks the system. Nothing is simulated:
/// a refused permission stays refused until the user changes it in Settings.
@MainActor
enum PermissionGate {
    /// Notifications have no synchronous getter: `UNUserNotificationCenter.getNotificationSettings`
    /// is async. The last fetched value is cached here; `refreshNotifications()` (called by
    /// `ensure`, by PermissionsView and on `scenePhase == .active`) keeps it real.
    private static var notificationState: PermissionState = .notDetermined

    /// Current real state. For `.notifications`, returns the cached value —
    /// call `refreshNotifications()` first when an up-to-date value matters.
    static func state(_ kind: PermissionKind) -> PermissionState {
        switch kind {
        case .camera:
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: return .authorized
            case .notDetermined: return .notDetermined
            case .denied, .restricted: return .denied
            @unknown default: return .denied
            }
        case .microphone:
            switch AVAudioApplication.shared.recordPermission {
            case .granted: return .authorized
            case .undetermined: return .notDetermined
            case .denied: return .denied
            @unknown default: return .denied
            }
        case .photos:
            switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
            case .authorized: return .authorized
            case .limited: return .limited
            case .notDetermined: return .notDetermined
            case .denied, .restricted: return .denied
            @unknown default: return .denied
            }
        case .notifications:
            return notificationState
        }
    }

    /// Fetches the real notification authorization and updates the cache.
    @discardableResult
    static func refreshNotifications() async -> PermissionState {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .ephemeral: notificationState = .authorized
        case .provisional: notificationState = .limited
        case .notDetermined: notificationState = .notDetermined
        case .denied: notificationState = .denied
        @unknown default: notificationState = .denied
        }
        return notificationState
    }

    /// Asks the system for one permission, only when it has never been asked.
    /// Returns the resulting state (`.denied` when the user refuses or refuses in Settings).
    @discardableResult
    static func request(_ kind: PermissionKind) async -> PermissionState {
        switch kind {
        case .camera:
            if state(kind) == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .video)
            }
        case .microphone:
            if state(kind) == .notDetermined {
                _ = await AVAudioApplication.requestRecordPermission()
            }
        case .photos:
            if state(kind) == .notDetermined {
                _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            }
        case .notifications:
            if await refreshNotifications() == .notDetermined {
                _ = try? await UNUserNotificationCenter.current()
                    .requestAuthorization(options: [.alert, .sound, .badge])
                await refreshNotifications()
            }
        }
        return state(kind)
    }

    /// Makes sure every listed permission is usable, asking the system the
    /// first time each one is needed. Returns false as soon as one is denied
    /// (the caller then shows `PermissionDeniedView` / `.permissionAlert`).
    static func ensure(_ kinds: [PermissionKind]) async -> Bool {
        for kind in kinds {
            if kind == .notifications { await refreshNotifications() }
            if state(kind).isUsable { continue }
            let result = await request(kind)
            if !result.isUsable { return false }
        }
        return true
    }

    /// Convenience for a single permission (`ensure(.camera)`, `ensure(.microphone)`, …).
    static func ensure(_ kind: PermissionKind) async -> Bool {
        await ensure([kind])
    }

    /// Camera + microphone together (video recording, video calls).
    static func ensureCameraAndMicrophone() async -> Bool {
        await ensure([.camera, .microphone])
    }

    static func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

/// Explains a missing permission and offers the two real ways forward:
/// ask the system (when never asked) or open the iOS Settings (when refused).
struct PermissionDeniedView: View {
    let kinds: [PermissionKind]
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var states: [PermissionKind: PermissionState] = [:]
    @State private var busy = false

    init(kinds: [PermissionKind]) {
        self.kinds = kinds
    }

    /// Single-kind convenience (`PermissionDeniedView(kind: .camera)`).
    init(kind: PermissionKind) {
        kinds = [kind]
    }

    private var missing: [PermissionKind] {
        kinds.filter { !(states[$0] ?? .notDetermined).isUsable }
    }

    private var needsSettings: Bool {
        missing.contains { (states[$0] ?? .notDetermined) == .denied }
    }

    private var canAsk: Bool {
        missing.contains { (states[$0] ?? .notDetermined) == .notDetermined }
    }

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: kinds.first?.icon ?? "lock.fill")
                .font(.system(size: 40))
                .foregroundStyle(Nova.cyan)
                .frame(width: 92, height: 92)
                .glass(46, glow: true)
            Text("Autorisation requise")
                .font(.title3.bold())
                .foregroundStyle(.white)
            ForEach(missing.isEmpty ? kinds : missing, id: \.self) { kind in
                VStack(spacing: 4) {
                    Text(kind.titleKey)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(kind.explanationKey)
                        .font(.subheadline)
                        .foregroundStyle(Nova.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            Text("Vous pourrez changer ce choix à tout moment dans Réglages > NovaMeet.")
                .font(.footnote)
                .foregroundStyle(Nova.secondary)
                .multilineTextAlignment(.center)
            if canAsk {
                Button {
                    Task { await askAgain() }
                } label: {
                    if busy {
                        ProgressView().tint(.white)
                    } else {
                        Text("Autoriser")
                    }
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Nova.gradient, in: Capsule())
                .disabled(busy)
            }
            if needsSettings {
                Button {
                    PermissionGate.openSettings()
                } label: {
                    Text("Ouvrir les réglages")
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .glass(26)
            }
        }
        .padding(24)
        .task { await reload() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await reload() } }
        }
    }

    private func askAgain() async {
        busy = true
        for kind in missing where (states[kind] ?? .notDetermined) == .notDetermined {
            _ = await PermissionGate.request(kind)
        }
        busy = false
        await reload()
    }

    private func reload() async {
        if kinds.contains(.notifications) { await PermissionGate.refreshNotifications() }
        var fresh: [PermissionKind: PermissionState] = [:]
        for kind in kinds { fresh[kind] = PermissionGate.state(kind) }
        states = fresh
    }
}

private struct PermissionAlertModifier: ViewModifier {
    let kinds: [PermissionKind]
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content.alert("Autorisation requise", isPresented: $isPresented) {
            if kinds.contains(where: { PermissionGate.state($0) == .denied || $0 == .notifications }) {
                Button("Ouvrir les réglages") { PermissionGate.openSettings() }
            }
            Button("Annuler", role: .cancel) { isPresented = false }
        } message: {
            if kinds.count == 1, let kind = kinds.first {
                Text(kind.explanationKey)
            } else {
                Text("Certaines autorisations sont nécessaires pour continuer. Vous pourrez les modifier à tout moment dans Réglages > NovaMeet.")
            }
        }
    }
}

extension View {
    /// Presents an explanation alert with an "Ouvrir les réglages" button when a permission is missing.
    func permissionAlert(_ kinds: [PermissionKind], isPresented: Binding<Bool>) -> some View {
        modifier(PermissionAlertModifier(kinds: kinds, isPresented: isPresented))
    }

    /// Single-kind convenience (`… .permissionAlert(.microphone, isPresented: $show)`).
    func permissionAlert(_ kind: PermissionKind, isPresented: Binding<Bool>) -> some View {
        permissionAlert([kind], isPresented: isPresented)
    }
}
