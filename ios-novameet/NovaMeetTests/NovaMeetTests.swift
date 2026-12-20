//
//  NovaMeetTests.swift
//  NovaMeetTests
//
//  Created by Rork on November 8, 2026.
//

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

}
