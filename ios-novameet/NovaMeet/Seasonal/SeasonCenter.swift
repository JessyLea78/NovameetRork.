import Observation
import SwiftUI

/// Compatibilité pour les modules intouchables (Mini Nova, Games) qui
/// référencent encore ce centre : aucune ambiance n'est jamais active,
/// le rendu permanent et normal s'applique donc partout.
@Observable
final class SeasonCenter {
    static let shared = SeasonCenter()
    var activeKind: String { "none" }
    func loadIfNeeded() async {}
}

/// Habillage historique devenu vide : ne dessine rien.
struct ChristmasHat: View {
    var body: some View { EmptyView() }
}

/// Bannière historique devenue vide : ne dessine rien.
struct ProfileBannerFestive: View {
    var body: some View { EmptyView() }
}
