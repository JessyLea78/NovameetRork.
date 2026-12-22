//
//  NovaMeetTests.swift
//  NovaMeetTests
//
//  Created by Rork on November 8, 2026.
//

import Foundation
import Testing
@testable import NovaMeet

struct NovaMeetTests {

    @Test func example() async throws {
        // Write your test here and use APIs like `#expect(...)` to check expected conditions.
    }

    @Test func founderInvitationDeliveryRequiresPersistedInboxIds() throws {
        let payload = #"{"invitation_id":"11111111-1111-1111-1111-111111111111","notification_id":"22222222-2222-2222-2222-222222222222","in_app_notification_created":true}"#.data(using: .utf8)!
        let response = try JSONDecoder().decode(AdminAPI.FounderInvitationDelivery.self, from: payload)
        #expect(response.in_app_notification_created)
        #expect(response.invitation_id == UUID(uuidString: "11111111-1111-1111-1111-111111111111"))
        #expect(response.notification_id == UUID(uuidString: "22222222-2222-2222-2222-222222222222"))
    }

    // MARK: Réponses aux stories — même règle que la contrainte SQL (migration 46)

    @Test func reponseVideRefusee() {
        #expect(!StoryReplyDraft("").canSend)
        #expect(!StoryReplyDraft("   \n  ").canSend)
        #expect(StoryReplyDraft("").validationMessage != nil)
    }

    @Test func reponseNormaleAcceptee() {
        let draft = StoryReplyDraft("  trop belle cette photo  ")
        #expect(draft.canSend)
        #expect(draft.normalized == "trop belle cette photo")
        #expect(draft.validationMessage == nil)
    }

    @Test func reponseLimite500() {
        let juste = StoryReplyDraft(String(repeating: "a", count: 500))
        #expect(juste.canSend)
        let trop = StoryReplyDraft(String(repeating: "a", count: 501))
        #expect(!trop.canSend)
        #expect(trop.isTooLong)
    }

    @Test func lesEspacesDeBordNeComptentPasDansLaLimite() {
        let draft = StoryReplyDraft("  " + String(repeating: "a", count: 500) + "  ")
        #expect(draft.canSend)
        #expect(draft.normalized.count == 500)
    }


    // MARK: Badges — logique métier, aucune dépendance à l'interface

    @Test func badgeSousLePlafond() {
        #expect(BadgeText.compact(0) == "0")
        #expect(BadgeText.compact(1) == "1")
        #expect(BadgeText.compact(7) == "7")
        #expect(BadgeText.compact(99) == "99")
    }

    @Test func badgeAuDelaDuPlafond() {
        #expect(BadgeText.compact(100) == "99+")
        #expect(BadgeText.compact(4_321) == "99+")
    }

    @Test func badgeValeurIncoherente() {
        #expect(BadgeText.compact(-5) == "0")
    }

    @Test func badgeAffichage() {
        #expect(BadgeText.shows(1))
        #expect(!BadgeText.shows(0))
        #expect(!BadgeText.shows(-3))
    }


    // MARK: Miniatures vidéo — clé de cache et rafraîchissement (lot 3)

    @Test func miniatureMemeUrlMemeNom() {
        let url = URL(string: "https://cdn.example.com/video.mp4")!
        #expect(VideoThumbnailKey.fileName(for: url) == VideoThumbnailKey.fileName(for: url))
    }

    @Test func miniatureUrlsDifferentesNomsDifferents() {
        let a = URL(string: "https://cdn.example.com/a.mp4")!
        let b = URL(string: "https://cdn.example.com/b.mp4")!
        #expect(VideoThumbnailKey.fileName(for: a) != VideoThumbnailKey.fileName(for: b))
    }

    @Test func miniatureTailleDansLeNom() {
        let url = URL(string: "https://cdn.example.com/v.mp4")!
        #expect(VideoThumbnailKey.fileName(for: url, pixelSize: 320).hasSuffix("-320.jpg"))
        #expect(VideoThumbnailKey.fileName(for: url).hasSuffix("-\(VideoThumbnailKey.maxPixelSize).jpg"))
    }

    @Test func miniatureRafraichissement() {
        let now = Date()
        #expect(VideoThumbnailKey.needsRefresh(fileExists: false, fileSize: nil, generatedAt: nil, now: now))
        #expect(VideoThumbnailKey.needsRefresh(fileExists: true, fileSize: 0, generatedAt: now, now: now))
        #expect(!VideoThumbnailKey.needsRefresh(fileExists: true, fileSize: 1024, generatedAt: now, now: now))
        let vieux = now.addingTimeInterval(-VideoThumbnailKey.maxAge - 60)
        #expect(VideoThumbnailKey.needsRefresh(fileExists: true, fileSize: 1024, generatedAt: vieux, now: now))
    }

    // MARK: - Lot 4 : recherche d'un profil à inviter

    @Test func inviteSearchIgnoresSurroundingSpacesAndAtSign() {
        let query = InviteSearchQuery("  @jessy  ")
        #expect(query.normalized == "jessy")
        #expect(query.canSearch)
        #expect(query.validationMessage == nil)
    }

    @Test func inviteSearchNeedsTwoCharacters() {
        #expect(InviteSearchQuery("").canSearch == false)
        #expect(InviteSearchQuery(" @ ").canSearch == false)
        #expect(InviteSearchQuery("a").canSearch == false)
        #expect(InviteSearchQuery("Jo").canSearch == true)
        #expect(InviteSearchQuery("").validationMessage != nil)
    }

    @Test func inviteSearchLabelNeverShowsAnEmptyName() {
        #expect(InviteSearchQuery.label(for: nil, username: "nova") == "@nova")
        #expect(InviteSearchQuery.label(for: "   ", username: "nova") == "@nova")
        #expect(InviteSearchQuery.label(for: "Nova Meet", username: "nova") == "Nova Meet · @nova")
    }

    // MARK: - Robustesse : migrations pas encore déployées

    @Test func objetServeurManquantReconnu() {
        #expect(ServerFeature.isMissingServerObject("relation \"public.story_replies\" does not exist"))
        #expect(ServerFeature.isMissingServerObject("ERROR: 42P01"))
        #expect(ServerFeature.isMissingServerObject("Could not find the function public.create_founder_invitation_for_user"))
        #expect(ServerFeature.isMissingServerObject("n'existe pas"))
    }

    @Test func vraieErreurNonConfondue() {
        #expect(!ServerFeature.isMissingServerObject("JWT expired"))
        #expect(!ServerFeature.isMissingServerObject("network connection was lost"))
        #expect(!ServerFeature.isMissingServerObject("permission denied for table story_replies"))
    }

    @Test func messagesDeDegradationDefinis() {
        #expect(!ServerFeature.replyUnavailableMessage.isEmpty)
        #expect(!ServerFeature.inviteUnavailableMessage.isEmpty)
        #expect(ServerFeature.replyUnavailableMessage != ServerFeature.inviteUnavailableMessage)
    }
}

// MARK: - Configuration serveur embarquée et démarrage réel

/// Ces tests portent sur la configuration réellement compilée dans l'application :
/// c'est elle qui décidait de l'écran « NovaMeet n'arrive pas à joindre son serveur ».
@Suite(.serialized)
struct ConfigurationServeurTests {

    @Test func identifiantsPublicsEmbarques() {
        #expect(!Config.EXPO_PUBLIC_SUPABASE_URL.isEmpty, "URL Supabase absente du binaire compilé")
        #expect(!Config.EXPO_PUBLIC_SUPABASE_ANON_KEY.isEmpty, "clé publique absente du binaire compilé")
        #expect(Config.EXPO_PUBLIC_SUPABASE_URL == "https://konpsvqdyqrbmcfefabu.supabase.co")
        #expect(Config.EXPO_PUBLIC_SUPABASE_ANON_KEY.hasPrefix("sb_publishable_"))
        // Aucune clé secrète ne doit jamais être embarquée.
        #expect(!Config.EXPO_PUBLIC_SUPABASE_ANON_KEY.hasPrefix("sb_secret_"))
        #expect(!Config.EXPO_PUBLIC_SUPABASE_ANON_KEY.hasPrefix("service_role"))
    }

    @Test func applicationConfiguree() {
        // Exactement le test qui décide entre l'écran normal et le bandeau d'erreur.
        #expect(Supa.isConfigured)
    }

    @Test func serveurRéellementJoignable() async throws {
        var requete = URLRequest(url: URL(string: Config.EXPO_PUBLIC_SUPABASE_URL + "/auth/v1/health")!)
        requete.timeoutInterval = 30
        requete.setValue(Config.EXPO_PUBLIC_SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        let (donnees, reponse) = try await URLSession.shared.data(for: requete)
        let code = (reponse as? HTTPURLResponse)?.statusCode ?? 0
        #expect(code == 200, "le serveur Supabase n'a pas répondu 200 (code \(code))")
        #expect(String(decoding: donnees, as: UTF8.self).contains("GoTrue"))
    }

    @MainActor
    @Test func demarrageAboutitSansBandeau() async {
        let session = AppSession()
        #expect(session.phase != .misconfigured, "l'app s'ouvrirait sur le bandeau de configuration")
        // L'écran de démarrage ne doit jamais rester figé : on attend l'état réel.
        var attente = 0
        while session.phase == .loading && attente < 200 {
            try? await Task.sleep(for: .milliseconds(100))
            attente += 1
        }
        #expect(session.phase != .loading, "l'app resterait bloquée sur le logo")
    }
}
