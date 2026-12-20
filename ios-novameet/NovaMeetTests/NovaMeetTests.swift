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
