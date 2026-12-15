import Foundation
import UserNotifications

/// Welcome letter of the 100 first founders + exclusive local notification delivered
/// right after a successful `claim_founder` (migration 24 also inserts the matching
/// in-app notification server-side via the `app_roles_founder_welcome` trigger).
enum FounderWelcome {
    static let letter = "Bienvenue dans l’histoire.\n\nLes grandes aventures commencent avec ceux qui osent y croire avant tout le monde.\n\nVous avez été sélectionné pour faire partie des 100 premiers membres fondateurs de NovaMeet.\n\nVotre créativité, vos publications, vos invitations et votre engagement contribueront à construire l’avenir de notre communauté.\n\nVous ne rejoignez pas simplement un réseau social. Vous participez à son histoire.\n\nVotre statut vous donne accès à Nova Premium Édition Fondateur, à Nova Rewards et à de futurs avantages exclusifs.\n\nAucune rémunération n’est active actuellement. Un futur programme de monétisation pourra récompenser les créateurs éligibles lorsque celui-ci sera officiellement lancé."

    static let notificationText = "Votre invitation exclusive est arrivée ! Vous faites désormais partie des 100 membres fondateurs de NovaMeet. Une nouvelle aventure commence."

    /// Schedules the exclusive welcome notification. Call it once the `claim_founder`
    /// RPC has succeeded (see InvitationSheet, the only claim call site).
    static func deliver(number: Int?) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let content = UNMutableNotificationContent()
        content.title = "NovaMeet"
        content.body = notificationText
        content.sound = .default
        let id = number.map { "founder-welcome-\($0)" } ?? "founder-welcome"
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        center.add(request)
    }
}
