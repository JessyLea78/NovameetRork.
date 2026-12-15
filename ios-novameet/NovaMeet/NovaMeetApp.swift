import SwiftUI

/// Sur iPad (largeur régulière), l'app occupe toute la fenêtre : la mise en page
/// multi-colonnes de MainTabView (barre latérale, Messages/Paramètres en deux colonnes)
/// gère elle-même les largeurs ; les écrans hors connexion sont centrés en largeur
/// lisible dans RootView. Sur iPhone compact, rien ne change.
struct IPadFrame<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var hSize
    @ViewBuilder var content: Content

    var body: some View {
        if hSize == .regular {
            ZStack {
                Color.black.ignoresSafeArea()
                content
            }
        } else {
            content
        }
    }
}

@main
struct NovaMeetApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session = AppSession()
    @State private var toast = ToastCenter()

    init() {
        // Cache réseau plus large : AsyncImage réutilise les images déjà vues (bande passante, batterie, fluidité).
        URLCache.shared = URLCache(memoryCapacity: 64 * 1024 * 1024, diskCapacity: 400 * 1024 * 1024)
    }

    var body: some Scene {
        WindowGroup {
            IPadFrame {
                RootView()
                    .environment(session)
                    .environment(toast)
                    .environment(CallManager.shared)
            }
        }
    }
}
