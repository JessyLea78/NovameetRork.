import SwiftUI

/// "Autorisations de l'application": the real state of every runtime permission
/// NovaMeet uses, with what each one is for and the way to grant it.
/// Refreshed on appear and whenever the app becomes active again (e.g. after
/// returning from the iOS Settings), so the chips always tell the truth.
struct PermissionsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var states: [PermissionKind: PermissionState] = [:]
    @State private var busyKind: PermissionKind?

    var body: some View {
        List {
            Section {
                Text("NovaMeet n'utilise ces autorisations que pour les fonctions que vous lancez : appareil photo, messages vocaux, appels, galerie et alertes. Aucune n'est jamais utilisée en arrière-plan pour vous suivre.")
                    .font(.footnote)
                    .foregroundStyle(Nova.secondary)
            }
            ForEach(PermissionKind.allCases, id: \.self) { kind in
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: kind.icon)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Nova.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Text(kind.titleKey)
                            .font(.body)
                            .foregroundStyle(.white)
                        Spacer()
                        statusChip(states[kind] ?? .notDetermined)
                    }
                    actionRow(for: kind, state: states[kind] ?? .notDetermined)
                } footer: {
                    Text(kind.explanationKey)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.5))
        .navigationTitle("Autorisations de l'application")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .task { await reload() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await reload() } }
        }
    }

    private func statusChip(_ state: PermissionState) -> some View {
        Text(state.titleKey)
            .font(.caption.weight(.semibold))
            .foregroundStyle(chipColor(state))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(chipColor(state).opacity(0.15), in: Capsule())
            .overlay(Capsule().strokeBorder(chipColor(state).opacity(0.4), lineWidth: 1))
    }

    private func chipColor(_ state: PermissionState) -> Color {
        switch state {
        case .authorized: return Nova.mint
        case .denied: return Nova.danger
        case .notDetermined: return Nova.secondary
        case .limited: return Nova.amber
        }
    }

    @ViewBuilder
    private func actionRow(for kind: PermissionKind, state: PermissionState) -> some View {
        switch state {
        case .notDetermined:
            Button {
                Task { await authorize(kind) }
            } label: {
                HStack(spacing: 8) {
                    if busyKind == kind {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                        Text("Autoriser")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Nova.gradient, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(busyKind != nil)
        case .denied, .limited:
            Button {
                PermissionGate.openSettings()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "gearshape.fill")
                    Text("Ouvrir les réglages")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .glass(22)
            }
            .buttonStyle(.plain)
        case .authorized:
            EmptyView()
        }
    }

    private func authorize(_ kind: PermissionKind) async {
        busyKind = kind
        _ = await PermissionGate.request(kind)
        busyKind = nil
        await reload()
    }

    private func reload() async {
        await PermissionGate.refreshNotifications()
        var fresh: [PermissionKind: PermissionState] = [:]
        for kind in PermissionKind.allCases { fresh[kind] = PermissionGate.state(kind) }
        states = fresh
    }
}
