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
