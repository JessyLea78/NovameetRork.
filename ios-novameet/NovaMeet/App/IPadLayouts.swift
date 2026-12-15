import SwiftUI

/// Grand écran (largeur régulière) : mises en page multi-colonnes construites
/// par-dessus les vues existantes, sans toucher à leur logique.
/// Sur iPhone (compact), chaque enveloppe rend exactement la vue d'origine.

extension View {
    /// Sur compact, la barre système reste masquée (barre personnalisée NovaMeet) ;
    /// sur régulier, elle doit rester visible pour que la barre latérale adaptative s'affiche.
    /// Barre latérale adaptative sur largeur régulière ; sur compact, le style par défaut
    /// (barre inférieure système, masquée) reste inchangé.
    @ViewBuilder
    func tabViewStyleIfRegular(_ hSize: UserInterfaceSizeClass?) -> some View {
        if hSize == .regular {
            self.tabViewStyle(.sidebarAdaptable)
        } else {
            self
        }
    }

    @ViewBuilder
    func novaTabBarVisibility(_ hSize: UserInterfaceSizeClass?) -> some View {
        if hSize == .regular {
            self
        } else {
            self.toolbar(.hidden, for: .tabBar)
        }
    }
}

/// Accueil iPad : fil centré en largeur lisible + colonne latérale (explorer, suggestions).
struct IPadHomeLayout: View {
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        if hSize == .regular {
            HStack(spacing: 0) {
                HomeView()
                    .frame(maxWidth: 740)
                    .frame(maxWidth: .infinity)
                Divider().background(Color.white.opacity(0.08))
                IPadHomeSidePanel()
                    .frame(width: 330)
            }
        } else {
            HomeView()
        }
    }
}

/// Colonne latérale de l'accueil iPad : raccourcis (Passeport, Trends, Recherche) et suggestions de membres.
struct IPadHomeSidePanel: View {
    @Environment(AppSession.self) private var session
    @State private var suggestions: [Profile] = []

    var body: some View {
        ZStack {
            Nova.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("À explorer")
                        .font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    cardLink(value: Route.passport, icon: "globe.europe.africa.fill", tint: Nova.cyan,
                             title: "Passeport", subtitle: "Qui est éveillé dans le monde")
                    NavigationLink { TrendsView() } label: {
                        cardContent(icon: "flame.fill", tint: Nova.pink, title: "Nova Trends", subtitle: "Les tendances de la communauté")
                    }
                    .buttonStyle(.plain)
                    cardLink(value: Route.search, icon: "magnifyingglass", tint: Nova.violet,
                             title: "Recherche", subtitle: "Personnes, villes, #tags")
                    cardLink(value: Route.games, icon: "gamecontroller.fill", tint: Nova.amber,
                             title: "NovaGames", subtitle: "Jeux solo et en ligne")

                    if !suggestions.isEmpty {
                        Text("Suggestions")
                            .font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                            .padding(.top, 6)
                        ForEach(suggestions) { p in
                            NavigationLink(value: Route.profile(p.id)) {
                                HStack(spacing: 12) {
                                    Avatar(url: p.avatarURL, name: p.name, size: 46)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                        Text("@\(p.username)").font(.subheadline).foregroundStyle(Nova.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Nova.secondary)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .glass(16)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer(minLength: 20)
                }
                .padding(16)
            }
        }
        .task(id: session.userId) {
            suggestions = (try? await API.recentProfiles(excluding: session.userId)) ?? []
        }
    }

    private func cardLink(value: Route, icon: String, tint: Color, title: String, subtitle: String) -> some View {
        NavigationLink(value: value) {
            cardContent(icon: icon, tint: tint, title: title, subtitle: subtitle)
        }
        .buttonStyle(.plain)
    }

    private func cardContent(icon: String, tint: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(subtitle).font(.subheadline).foregroundStyle(Nova.secondary).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Nova.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(16)
    }
}

/// Vidéos iPad : la colonne plein écran verticale reste centrée en portrait lisible.
struct IPadVideosLayout: View {
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        if hSize == .regular {
            ZStack {
                Color.black.ignoresSafeArea()
                VideosView().frame(maxWidth: 560)
            }
        } else {
            VideosView()
        }
    }
}

/// Profil iPad : contenu centré en largeur lisible plutôt qu'étiré sur tout le panneau.
struct IPadProfileLayout: View {
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        if hSize == .regular {
            ZStack {
                Nova.bg.ignoresSafeArea()
                MyProfileView().frame(maxWidth: 780)
            }
        } else {
            MyProfileView()
        }
    }
}

/// Messages iPad : liste des conversations + discussion côte à côte (NavigationSplitView).
/// La colonne liste réutilise ConversationsView telle quelle ; ses NavigationLink(.chat)
/// sont résolus par la pile du détail, qui partage le même chemin `router.messages`
/// (deep links et notifications push inchangés). Compact : exactement l'écran actuel.
struct IPadMessagesLayout: View {
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(Router.self) private var router

    var body: some View {
        if hSize == .regular {
            NavigationSplitView {
                ConversationsView()
                    .navigationSplitViewColumnWidth(min: 320, ideal: 360, max: 420)
            } detail: {
                NavigationStack(path: Bindable(router).messages) {
                    ZStack {
                        NovaBackground(intensity: 0.7)
                        EmptyState(icon: "bubble.left.and.bubble.right", title: "Messages",
                                   message: "Choisissez une conversation pour commencer à discuter.")
                    }
                }
                .novaDestinations()
            }
        } else {
            NavigationStack(path: Bindable(router).messages) {
                ConversationsView().novaDestinations()
            }
        }
    }
}

/// Paramètres iPad : liste + détail côte à côte, mêmes routes (.settings et sous-routes)
/// que l'écran poussé depuis le profil sur iPhone. Compact : inchangé.
struct IPadSettingsLayout: View {
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(Router.self) private var router

    var body: some View {
        if hSize == .regular {
            NavigationSplitView {
                SettingsView()
                    .navigationSplitViewColumnWidth(min: 340, ideal: 380, max: 440)
            } detail: {
                NavigationStack(path: Bindable(router).settings) {
                    ZStack {
                        NovaBackground(intensity: 0.5)
                        EmptyState(icon: "gearshape.fill", title: "Paramètres",
                                   message: "Choisissez un réglage pour l’afficher ici.")
                    }
                }
                .novaDestinations()
            }
        } else {
            NavigationStack(path: Bindable(router).settings) {
                SettingsView().novaDestinations()
            }
        }
    }
}
