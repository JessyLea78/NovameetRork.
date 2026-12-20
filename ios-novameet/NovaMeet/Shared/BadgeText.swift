import Foundation

/// Formatage des compteurs affichés dans les badges (notifications, messages).
/// Isolé ici pour être testable sans interface : la règle métier est « au-delà de 99,
/// on affiche 99+ », et un compteur négatif (valeur incohérente côté serveur) s'affiche 0.
nonisolated enum BadgeText {
    static let cap = 99

    static func compact(_ count: Int) -> String {
        if count > cap { return "\(cap)+" }
        return String(max(count, 0))
    }

    /// Vrai si le badge doit être affiché.
    static func shows(_ count: Int) -> Bool { count > 0 }
}
