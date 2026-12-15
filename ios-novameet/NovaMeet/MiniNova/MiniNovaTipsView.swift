import SwiftUI

/// « Conseils de Mini Nova » : interrupteur, mascotte, tous les conseils
/// (relecture manuelle) et réinitialisation complète. Local uniquement.
struct MiniNovaTipsView: View {
    @State private var coach = MiniNovaCoach.shared
    @State private var confirmReset = false

    var body: some View {
        @Bindable var coach = coach
        List {
            Section {
                Toggle(isOn: $coach.enabled) {
                    HStack(spacing: 12) {
                        MiniNovaMascot(size: 30, expression: .happy)
                            .frame(width: 38, height: 38)
                        Text("Conseils de Mini Nova").foregroundStyle(.white)
                    }
                }
                .tint(Nova.cyan)
            } footer: {
                Text("Mini Nova affiche un conseil au moment où il peut vous aider, jamais pendant un appel ou un LIVE. Désactivez-la ici à tout moment : plus aucun conseil ne s'affichera.")
            }

            Section("Tous les conseils") {
                ForEach(MiniNovaCoachTip.catalog) { tip in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            MiniNovaMascot(size: 26, expression: tip.expression)
                                .frame(width: 36, height: 36)
                            Text(tip.title).font(.headline).foregroundStyle(.white)
                            Spacer()
                            if coach.shownIds.contains(tip.id) {
                                Text("Vu").font(.caption.weight(.bold)).foregroundStyle(Nova.mint)
                            }
                        }
                        Text(tip.body).font(.subheadline).foregroundStyle(Nova.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            Haptics.tap()
                            coach.preview(tip)
                        } label: {
                            Label("Revoir ce conseil", systemImage: "eye")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Nova.cyan)
                        }
                        .buttonStyle(.plain)
                        .disabled(!coach.enabled)
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                Button(role: .destructive) {
                    confirmReset = true
                } label: {
                    Label("Revoir les conseils de Mini Nova", systemImage: "arrow.counterclockwise")
                }
            } footer: {
                Text("Les conseils déjà vus pourront réapparaître une fois. Mini Nova reste activée ou désactivée selon l'interrupteur ci-dessus.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(NovaBackground(intensity: 0.5))
        .navigationTitle("Conseils de Mini Nova")
        .navigationBarTitleDisplayMode(.inline)
        .novaNavBar()
        .confirmationDialog("Revoir les conseils ?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Tout réinitialiser", role: .destructive) { coach.resetAll() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Tous les conseils pourront être affichés à nouveau, une fois chacun.")
        }
    }
}
