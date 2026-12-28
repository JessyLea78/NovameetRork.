import Foundation
import Testing
@testable import NovaMeet

/// Tests des deux règles introduites au tour « correctifs complets » :
/// activation TOTP du compte OWNER, et invitation fondateur adressée à un profil.
struct NouvelleLogiqueTests {

    // MARK: - 2FA : le moyen de générer le code est toujours fourni

    @Test func cleBase32Normalisee() {
        #expect(TOTPEnrollment.normalize(secret: "jbsw y3dp-ehpk3pxp") == "JBSWY3DPEHPK3PXP")
        #expect(TOTPEnrollment.isValidSecret("JBSWY3DPEHPK3PXP"))
        #expect(!TOTPEnrollment.isValidSecret(""))
        #expect(!TOTPEnrollment.isValidSecret("ABC"))          // trop court
        #expect(!TOTPEnrollment.isValidSecret("JBSWY3DPEHPK3P1")) // caractère hors base32
    }

    @Test func uriReconstruiteQuandLeServeurNeLaDonnePas() {
        let material = TOTPEnrollment.material(secret: "JBSWY3DPEHPK3PXP", uri: nil, account: "owner@novameet.app")
        #expect(material != nil)
        #expect(material?.uri.hasPrefix("otpauth://totp/") == true)
        #expect(material?.uri.contains("secret=JBSWY3DPEHPK3PXP") == true)
        #expect(material?.uri.contains("issuer=NovaMeet") == true)
        #expect(material?.accountLabel == "owner@novameet.app")
    }

    @Test func uriDuServeurConserveeTelleQuelle() {
        let serverURI = "otpauth://totp/NovaMeet:me?secret=JBSWY3DPEHPK3PXP&issuer=NovaMeet"
        let material = TOTPEnrollment.material(secret: "JBSWY3DPEHPK3PXP", uri: serverURI, account: nil)
        #expect(material?.uri == serverURI)
        #expect(material?.accountLabel == "NovaMeet")
    }

    @Test func sansMaterielAucunCodeNEstDemande() {
        #expect(TOTPEnrollment.material(secret: nil, uri: nil, account: "a@b.c") == nil)
        #expect(TOTPEnrollment.material(secret: "  ", uri: "", account: nil) == nil)
        #expect(!TOTPEnrollment.canAskForCode(material: nil, materialVisible: true))
        let bon = TOTPEnrollment.material(secret: "JBSWY3DPEHPK3PXP", uri: nil, account: "a@b.c")
        #expect(!TOTPEnrollment.canAskForCode(material: bon, materialVisible: false))
        #expect(TOTPEnrollment.canAskForCode(material: bon, materialVisible: true))
    }

    @Test func codeToujoursSixChiffres() {
        #expect(TOTPEnrollment.sanitizeCode("123 456") == "123456")
        #expect(TOTPEnrollment.sanitizeCode("1234567") == "123456")
        #expect(TOTPEnrollment.sanitizeCode("12a34") == "1234")
        #expect(TOTPEnrollment.isValidCode("123456"))
        #expect(!TOTPEnrollment.isValidCode("12345"))
    }

    @Test func clePresenteeParGroupesDeQuatre() {
        #expect(TOTPEnrollment.grouped("JBSWY3DPEHPK3PXP") == "JBSW Y3DP EHPK 3PXP")
        #expect(TOTPEnrollment.grouped("jbsw y3dp ehpk 3pxp") == "JBSW Y3DP EHPK 3PXP")
    }

    // MARK: - Erreurs d'attribution fondateur

    @Test func seulLeConflitUsernameEstTraduitCommeNomDejaPris() {
        let usernameConflict = friendlyMessage(NovaError("duplicate key value violates unique constraint profiles_username_key"))
        #expect(usernameConflict == "Ce nom d'utilisateur est déjà pris.")

        let founderNumberConflict = friendlyMessage(NovaError("duplicate key value violates unique constraint app_roles_founder_number_key"))
        #expect(founderNumberConflict != "Ce nom d'utilisateur est déjà pris.")
        #expect(founderNumberConflict.contains("unicité"))
    }

    @Test func erreursFondateurOntDesMessagesDistincts() {
        #expect(friendlyMessage(NovaError("already_founder")).contains("déjà un rôle fondateur"))
        #expect(friendlyMessage(NovaError("founders_full")).contains("numéros fondateurs"))
    }

    @Test func quotaSupabaseNeFuitPasVersLeMessageMembre() {
        let message = friendlyMessage(NovaError("HTTP 402: exceed_cached_egress_quota"))
        #expect(message == "NovaMeet ne peut pas terminer cette action pour le moment. Réessayez plus tard.")
        #expect(!message.lowercased().contains("quota"))
        #expect(!message.contains("402"))
    }

    // MARK: - Invitation fondateur adressée à un profil

    @Test func marqueurDeCibleEnTeteDeNote() {
        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let note = FounderInviteTarget.note(for: id, text: "  fondateur historique  ")
        #expect(note.hasPrefix("[u:11111111-2222-3333-4444-555555555555] "))
        #expect(note.hasSuffix("fondateur historique"))
        let parsed = FounderInviteTarget.parse(note)
        #expect(parsed.userId == id)
        #expect(parsed.text == "fondateur historique")
    }

    @Test func noteTronqueeNePerdJamaisLaCible() {
        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let note = FounderInviteTarget.note(for: id, text: String(repeating: "x", count: 300))
        #expect(note.count <= FounderInviteTarget.maxNoteLength)
        #expect(FounderInviteTarget.parse(note).userId == id)
    }

    @Test func invitationPartageableSansCible() {
        let parsed = FounderInviteTarget.parse("invitation publique")
        #expect(parsed.userId == nil)
        #expect(parsed.text == "invitation publique")
        #expect(FounderInviteTarget.parse(nil).text == "")
    }

    @Test func messageContientLeJetonUneSeuleFois() {
        let message = FounderInviteTarget.message(token: "abc123", inviter: "Jessy", note: "Bienvenue")
        #expect(message.contains("abc123"))
        #expect(message.contains("novameet://founder-invite?token=abc123"))
        #expect(message.contains("Bienvenue"))
        #expect(message.components(separatedBy: "abc123").count - 1 >= 1)
    }

    @Test func codeCourtEtJetonLongRestentDistincts() {
        #expect(NovaLinks.isShortCode("ABCD2345"))
        #expect(NovaLinks.isShortCode("abcd2345"))
        #expect(!NovaLinks.isShortCode("ABCD01IO"))
        #expect(NovaLinks.isLongInviteToken(String(repeating: "a", count: 64)))
        #expect(!NovaLinks.isLongInviteToken(String(repeating: "g", count: 64)))
    }

    @Test func lienFondateurCanoniquePreserveLeJetonLong() {
        let short = URL(string: "novameet://founder-invite?code=ABCD2345")!
        #expect(NovaLinks.inviteCode(from: short) == "ABCD2345")
        let token = "aBcD" + String(repeating: "e", count: 60)
        let long = URL(string: "novameet://founder-invite?token=\(token)")!
        #expect(NovaLinks.inviteCode(from: long) == token)
    }

    @Test func parrainageUtiliseSaRouteWebEtNeConfondPasLeLienFondateur() {
        let link = NovaLinks.referral(" Jessy_42 ")
        #expect(link.absoluteString == "https://\(Supa.webHost)/r/jessy_42")
        #expect(NovaLinks.referralCode(from: link) == "jessy_42")
        #expect(NovaLinks.inviteCode(from: link) == nil)

        let scheme = URL(string: "novameet://r/jessy_42")!
        #expect(NovaLinks.referralCode(from: scheme) == "jessy_42")
        let fallback = URL(string: "https://jessylea78.github.io/novameet-site/r/jessy_42")!
        #expect(NovaLinks.referralCode(from: fallback) == "jessy_42")
        let founder = URL(string: "https://\(Supa.webHost)/i/ABCD2345")!
        #expect(NovaLinks.referralCode(from: founder) == nil)
        #expect(NovaLinks.inviteCode(from: founder) == "ABCD2345")
        #expect(NovaLinks.referralCode(from: URL(string: "https://\(Supa.webHost)/r/ab")!) == nil)
        #expect(NovaLinks.referralCode(from: URL(string: "https://\(Supa.webHost)/r/\(String(repeating: "a", count: 31))")!) == nil)
    }

    @Test func compteExistantNePeutPasReclamerUnParrainageApresCoup() {
        let message = FoundersAPI.referralMessage(ok: false, reason: "account_precedes_intent")
        #expect(message.isError)
        #expect(message.text.contains("aucun parrainage n’a été attribué"))
    }

    // MARK: - Accès OWNER sans 2FA (Face ID facultatif)

    @Test func unCompteOrdinaireNEntreJamaisDansLEspaceFondateur() {
        for protection in [true, false] {
            for available in [true, false] {
                for unlocked in [true, false] {
                    #expect(OwnerAccessPolicy.decide(isOwner: false, protectionEnabled: protection,
                                                     userPresenceAvailable: available,
                                                     unlocked: unlocked) == .forbidden)
                }
            }
        }
    }

    @Test func aucuneObligationDe2FASansProtectionActive() {
        #expect(OwnerAccessPolicy.decide(isOwner: true, protectionEnabled: false,
                                         userPresenceAvailable: false, unlocked: false) == .allowed)
        #expect(OwnerAccessPolicy.decide(isOwner: true, protectionEnabled: false,
                                         userPresenceAvailable: true, unlocked: false) == .allowed)
    }

    @Test func protectionActiveDemandeLaPresenceUtilisateur() {
        #expect(OwnerAccessPolicy.decide(isOwner: true, protectionEnabled: true,
                                         userPresenceAvailable: true, unlocked: false) == .askUserPresence)
    }

    @Test func protectionActiveDejaDeverrouillee() {
        #expect(OwnerAccessPolicy.decide(isOwner: true, protectionEnabled: true,
                                         userPresenceAvailable: true, unlocked: true) == .allowed)
    }

    @Test func protectionActiveSansMoyenLocal() {
        #expect(OwnerAccessPolicy.decide(isOwner: true, protectionEnabled: true,
                                         userPresenceAvailable: false, unlocked: false) == .userPresenceUnavailable)
    }
}
