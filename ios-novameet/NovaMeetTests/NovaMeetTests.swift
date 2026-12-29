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

    @Test func videoUploadPolicyHonoreLesFrontieresSansReencoderLeFichier() {
        let limit = MediaUploadPolicy.maxVideoBytes
        #expect(MediaUploadPolicy.videoSizeError(fileSize: 0) == nil)
        #expect(MediaUploadPolicy.videoSizeError(fileSize: limit) == nil)
        #expect(MediaUploadPolicy.videoSizeError(fileSize: limit + 1)?.contains("qualité") == true)
        #expect(MediaUploadPolicy.videoContentType(pathExtension: "MP4") == "video/mp4")
        #expect(MediaUploadPolicy.videoContentType(pathExtension: "mov") == "video/quicktime")
        #expect(StorageFileUploadError(statusCode: 413).errorDescription?.contains("taille maximale") == true)
        #expect(StorageFileUploadError(statusCode: 403).errorDescription?.contains("HTTP 403") == true)
    }

    @Test func diagnosticDePublicationNExposePasLesCheminsNiLeTexteDeErreur() {
        let error = NSError(domain: "RLS", code: 42501,
                            userInfo: [NSLocalizedDescriptionKey: "caption=secret path=/private/user/file.mp4"])
        let summary = PublishFailureDiagnostic.summary(stage: "post_photo_row_insert", error: error)
        #expect(summary.contains("stage=post_photo_row_insert"))
        #expect(summary.contains("code=42501"))
        #expect(summary.contains("server=42501"))
        #expect(!summary.contains("secret"))
        #expect(!summary.contains("file.mp4"))
    }

    @Test func badgeLiveDeStoryNeCorrespondQuAuxDiffusionsActivesDeLaPersonne() throws {
        let host = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let other = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let liveData = #"[{"id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","host_id":"11111111-1111-1111-1111-111111111111","title":"En direct","kind":"individual","status":"live","comments_enabled":true,"max_viewers":100,"started_at":"2026-11-28T10:00:00Z","ended_at":null,"created_at":"2026-11-28T10:00:00Z"}]"#.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let lives = try decoder.decode([LiveRow].self, from: liveData)
        #expect(LiveStoryBadgePolicy.live(for: host, in: lives)?.isLive == true)
        #expect(LiveStoryBadgePolicy.live(for: other, in: lives) == nil)
        // The policy also rejects a stale/non-live row should one reach the view.
        let endedJSON = #"{"id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","host_id":"11111111-1111-1111-1111-111111111111","title":"En direct","kind":"individual","status":"ended","comments_enabled":true,"max_viewers":100,"started_at":"2026-11-28T10:00:00Z","ended_at":"2026-11-28T10:01:00Z","created_at":"2026-11-28T10:00:00Z"}"#.data(using: .utf8)!
        let ended = try decoder.decode(LiveRow.self, from: endedJSON)
        #expect(LiveStoryBadgePolicy.live(for: host, in: [ended]) == nil)
    }

    @Test func compteurLiveCouvreAucunUnPlusieursDebutEtFin() {
        let firstHost = UUID()
        let secondHost = UUID()
        let makeLive = { (hostId: UUID, status: String) in
            LiveRow(id: UUID(), hostId: hostId, title: "Test", kind: "individual",
                    status: status, commentsEnabled: true, maxViewers: 100,
                    startedAt: Date(), endedAt: status == "live" ? nil : Date(), createdAt: Date())
        }
        let first = makeLive(firstHost, "live")
        let second = makeLive(secondHost, "live")
        let ended = makeLive(firstHost, "ended")

        #expect(LiveBadgePolicy.count(in: []) == 0)
        #expect(LiveBadgePolicy.count(in: [first]) == 1)
        #expect(LiveBadgePolicy.count(in: [first, second]) == 2)
        #expect(LiveBadgePolicy.count(in: [first, ended]) == 1)
        #expect(LiveStoryBadgePolicy.live(for: firstHost, in: [ended]) == nil)
    }

    @Test func titreLiveAssocieLePseudoOuNomSansMasquerLeTitre() {
        #expect(LiveHubTitlePolicy.text(hostName: "Camille", title: "Conversation") == "Camille · Conversation")
        #expect(LiveHubTitlePolicy.text(hostName: "camille", title: "Conversation") == "camille · Conversation")
        #expect(LiveHubTitlePolicy.text(hostName: "  ", title: "Conversation") == "Conversation")
        #expect(LiveHubTitlePolicy.text(hostName: nil, title: "Conversation") == "Conversation")
    }

    @Test func ancienneURLPriveeEstReconstruiteEnCheminSignableSansRendreLeBucketPublic() {
        let url = "https://example.supabase.co/storage/v1/object/sign/private-media/owner-id/posts/image.jpg?token=expired"
        let ref = MediaRef.legacy(bucket: "media", path: nil, url: url)
        #expect(ref?.bucket == "private-media")
        #expect(ref?.path == "owner-id/posts/image.jpg")
        #expect(ref?.isPrivate == true)
    }

    @Test func urlPriveeAncienneCorrigeUnBucketParDefautMemeAvecCheminPresent() {
        let url = "https://example.supabase.co/storage/v1/object/sign/private-media/user/clip.mp4?token=expired"
        let ref = MediaRef.legacy(bucket: "media", path: "user/clip.mp4", url: url)
        #expect(ref?.bucket == "private-media")
        #expect(ref?.path == "user/clip.mp4")
    }

    @Test func ancienneImagePubliqueGardeSonURLEtSonCheminRegenerable() {
        let url = "https://example.supabase.co/storage/v1/object/public/media/user/avatar.jpg"
        let ref = MediaRef.legacy(bucket: nil, path: nil, url: url)
        #expect(ref?.bucket == "media")
        #expect(ref?.path == "user/avatar.jpg")
        #expect(ref?.publicURL == url)
        #expect(ref?.isPrivate == false)
    }

    @Test func ancienneURLSigneeDuBucketPublicRecupereLeCheminApresExpiration() {
        let url = "https://example.supabase.co/storage/v1/object/sign/media/owner/posts/photo.jpg?token=expired"
        let ref = MediaRef.legacy(bucket: "private-media", path: nil, url: url)
        #expect(ref?.bucket == "media")
        #expect(ref?.path == "owner/posts/photo.jpg")
        #expect(ref?.isPrivate == false)
        #expect(ref?.isSupabaseStorageReference == true)
    }

    @Test func URLCDNExterneAvecUnCheminLegacyResteExterne() {
        let url = "https://cdn.example.net/member/photo.jpg"
        let ref = MediaRef.legacy(bucket: "media", path: "member/photo.jpg", url: url)
        #expect(ref?.isSupabaseStorageReference == false)
        #expect(ref?.publicURL == url)
    }

    @Test func invitationLiveEncodeLesParametresRPCEtLeTypeDInvitation() throws {
        let live = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let user = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let data = try JSONEncoder().encode(LiveInvitationParams(live: live, user: user, role: "viewer"))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])
        #expect(json["p_live"] == live.uuidString)
        #expect(json["p_user"] == user.uuidString)
        #expect(json["p_role"] == "viewer")
        #expect(friendlyLiveMessage(NovaError("too_many_cohosts")).contains("Six co-animateurs"))
    }

    @Test func bulleLiveResteVisibleEtAnnonceLesDiffusionsReelles() {
        #expect(LiveBubbleCopy.title == "LIVE")
        #expect(LiveBubbleCopy.accessibilityLabel(liveCount: 0).contains("LIVE"))
        #expect(LiveBubbleCopy.accessibilityLabel(liveCount: 0).contains("découvrir les directs"))
        #expect(LiveBubbleCopy.accessibilityLabel(liveCount: 2).contains("2 diffusion(s) en cours"))
    }

    @Test func erreurCacheGameHistoryEstExpliqueeSansConfondreLesAutresErreurs() {
        let missing = GameHistoryErrorMessage.display(for: NovaError("PGRST205 game_history not found in schema cache"))
        #expect(missing.contains("n’expose pas encore"))
        #expect(missing.contains("Aucune ancienne partie n’a été supprimée"))
        let other = GameHistoryErrorMessage.display(for: NovaError("42501 row-level security"))
        #expect(other == "Action non autorisée.")
    }

    @Test func historiqueJeuDecodeResultatEtDetailQuiz() throws {
        let payload = #"{"id":"11111111-1111-1111-1111-111111111111","source_kind":"room","source_id":"22222222-2222-2222-2222-222222222222","sequence":1,"game":"quiz","started_at":"2026-11-28T10:00:00Z","finished_at":"2026-11-28T10:05:00Z","winner_id":"33333333-3333-3333-3333-333333333333","end_reason":"win","participants":["33333333-3333-3333-3333-333333333333"],"results":[{"user_id":"33333333-3333-3333-3333-333333333333","seat":0,"score":125,"points":3,"result":"win"}],"detail":{"quiz":{"questions":[{"q":"Capital?","a":["Paris","Rome"],"c":"geo","d":3}],"answers":{"0":{"0":{"choice":"Paris","remaining":8}}}}}}"#.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let row = try decoder.decode(GameHistoryEntry.self, from: payload)
        #expect(row.game == "quiz")
        #expect(row.results.first?.result == "win")
        #expect(row.results.first?.score == 125)
        #expect(row.detail["quiz"]["questions"].array.first?["d"].int == 3)
        #expect(row.detail["quiz"]["answers"]["0"]["0"]["choice"].string == "Paris")
    }

    @Test func storyReplyDMDeletionRejectsForeignAndEscapingStoragePaths() {
        let owner = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
        let other = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
        let conversation = UUID(uuidString: "CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC")!
        #expect(StoryReplyDraftStoragePath.isOwnedDMPath("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/dm/cccccccc-cccc-cccc-cccc-cccccccccccc/audio.m4a", userId: owner, conversationId: conversation))
        #expect(!StoryReplyDraftStoragePath.isOwnedDMPath("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/dm/cccccccc-cccc-cccc-cccc-cccccccccccc/audio.m4a", userId: owner, conversationId: conversation))
        #expect(!StoryReplyDraftStoragePath.isOwnedDMPath("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/dm/cccccccc-cccc-cccc-cccc-cccccccccccc/../audio.m4a", userId: owner, conversationId: conversation))
    }

    @Test func soloQuizHistoryRetainsQuestionAnswerThemeDifficultyAndExactPoints() {
        let question = QuizQuestion(q: "Capitale ?", answers: ["Paris", "Rome"], category: "Géographie",
                                    categoryKey: "geo", difficulty: 3)
        let row = QuizHistorySnapshot.record(question: question, selected: "Paris", remaining: 8.2, points: 127)
        let detail = QuizHistorySnapshot.detail(questions: [row.question], answers: [row.answers])
        #expect(detail["quiz"]["questions"].array.first?["q"].string == "Capitale ?")
        #expect(detail["quiz"]["questions"].array.first?["c"].string == "geo")
        #expect(detail["quiz"]["questions"].array.first?["d"].int == 3)
        #expect(detail["quiz"]["answers"]["0"]["0"]["choice"].string == "Paris")
        #expect(detail["quiz"]["answers"]["0"]["0"]["points"].int == 127)
    }

    @Test func photoTagCoordinatesRespectFitAndFillCropping() {
        let frame = CGSize(width: 100, height: 100)
        let fitPoint = PhotoTagPlacement.point(x: 0.5, y: 0.5, mediaAspect: 2, frame: frame, fill: false)
        #expect(fitPoint?.x == 50 && fitPoint?.y == 50)
        let fitCoordinates = PhotoTagPlacement.coordinates(at: CGPoint(x: 50, y: 50), mediaAspect: 2, frame: frame, fill: false)
        #expect(fitCoordinates?.x == 0.5 && fitCoordinates?.y == 0.5)
        #expect(PhotoTagPlacement.coordinates(at: CGPoint(x: 50, y: 5), mediaAspect: 2, frame: frame, fill: false)?.y == nil)
        #expect(PhotoTagPlacement.point(x: 0.1, y: 0.5, mediaAspect: 2, frame: frame, fill: true) == nil)
        let fillPoint = PhotoTagPlacement.point(x: 0.5, y: 0.5, mediaAspect: 2, frame: frame, fill: true)
        #expect(fillPoint?.x == 50 && fillPoint?.y == 50)
        let fillCoordinates = PhotoTagPlacement.coordinates(at: CGPoint(x: 50, y: 50), mediaAspect: 2, frame: frame, fill: true)
        #expect(fillCoordinates?.x == 0.5 && fillCoordinates?.y == 0.5)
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

    @Test func upsertTexteEffaceExplicitementUnAncienCheminAudio() throws {
        let row = StoryReplyDraftServerUpsert(userId: UUID(), storyId: UUID(), body: "texte",
                                              audioPath: nil, audioDuration: nil, updatedAt: Date())
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any])
        #expect(object["audio_path"] is NSNull)
        #expect(object["audio_duration"] is NSNull)
    }

    @Test func brouillonVocalServeurDecodeCheminEtDuree() throws {
        let data = #"{"body":"","audio_path":"11111111-1111-1111-1111-111111111111/story-drafts/clip.m4a","audio_duration":4.25}"#.data(using: .utf8)!
        let row = try JSONDecoder().decode(StoryReplyDraftServerRow.self, from: data)
        #expect(row.body.isEmpty)
        #expect(row.audioPath?.hasSuffix("/story-drafts/clip.m4a") == true)
        #expect(row.audioDuration == 4.25)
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
        // Integration check is opt-in: simulator CI must not depend on an external production
        // project's quota/availability. Enable only in an explicitly authorized backend test run.
        guard ProcessInfo.processInfo.environment["NOVAMEET_RUN_LIVE_BACKEND_TESTS"] == "1" else { return }
        var dernierCode = 0
        var dernierCorps = ""
        var derniereErreur: Error?
        // A genuine TLS/HTTP health request, with bounded retries for transient edge closes
        // (NSURLError -1200 / errSSLClosedNoNotify); all attempts failing still fails this test.
        for tentative in 1...3 {
            var requete = URLRequest(url: URL(string: Config.EXPO_PUBLIC_SUPABASE_URL + "/auth/v1/health")!)
            requete.timeoutInterval = 15
            requete.setValue(Config.EXPO_PUBLIC_SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
            do {
                let (donnees, reponse) = try await URLSession.shared.data(for: requete)
                dernierCode = (reponse as? HTTPURLResponse)?.statusCode ?? 0
                dernierCorps = String(decoding: donnees, as: UTF8.self)
                if dernierCode == 200 && dernierCorps.contains("GoTrue") { return }
            } catch {
                derniereErreur = error
            }
            if tentative < 3 { try await Task.sleep(for: .seconds(1)) }
        }
        if dernierCode == 0, let derniereErreur { throw derniereErreur }
        #expect(dernierCode == 200, "le serveur Supabase n'a pas répondu 200 (code \(dernierCode)) : \(dernierCorps)")
        #expect(dernierCorps.contains("GoTrue"))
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

struct Build51FocusedTests {
    @Test func commentaireVocalDecodeEtConstruitUnMediaPrive() throws {
        let user = UUID().uuidString, post = UUID().uuidString
        let json = "{\"id\":\"\(UUID().uuidString)\",\"post_id\":\"\(post)\",\"user_id\":\"\(user)\",\"body\":\"🎤 Commentaire vocal\",\"created_at\":0,\"media_path\":\"\(user.lowercased())/comment-audio/voice.m4a\",\"media_bucket\":\"private-media\",\"media_duration\":3.5}"
        let comment = try JSONDecoder().decode(NovaMeet.Comment.self, from: Data(json.utf8))
        #expect(comment.audio?.bucket == "private-media")
        #expect(comment.audio?.path?.hasSuffix("/comment-audio/voice.m4a") == true)
        #expect(comment.mediaDuration == 3.5)
    }

    @Test func cheminAudioBrouillonResteDansLeDossierPriveDuCompte() {
        let owner = UUID(), other = UUID()
        let valid = "\(owner.uuidString.lowercased())/story-drafts/clip.m4a"
        #expect(StoryReplyDraftStoragePath.isOwnerPath(valid, userId: owner))
        #expect(!StoryReplyDraftStoragePath.isOwnerPath(valid, userId: other))
        #expect(!StoryReplyDraftStoragePath.isOwnerPath("\(owner.uuidString)/dm/clip.m4a", userId: owner))
        #expect(!StoryReplyDraftStoragePath.isOwnerPath("\(owner.uuidString)/story-drafts/../clip.m4a", userId: owner))
    }

    @Test func deduplicationStoryNeMasqueQueLeMessageLieEquivalent() {
        let storyId = UUID(), sender = UUID(), owner = UUID(), conversation = UUID()
        let now = Date()
        let legacy = StoryReply(id: UUID(), storyId: storyId, userId: sender, body: "  coucou  ", createdAt: now, storyOwnerId: owner)
        func message(senderId: UUID = sender, body: String = "coucou", date: Date = now, linkedStory: UUID? = storyId) -> Message {
            Message(id: UUID(), conversationId: conversation, senderId: senderId, body: body,
                    mediaUrl: nil, mediaPath: nil, mediaBucket: nil, mediaKind: nil, createdAt: date,
                    sharedPostId: nil, storyId: linkedStory)
        }
        #expect(StoryReplyDeduplication.legacyOnly([legacy], messages: [message()]).isEmpty)
        #expect(StoryReplyDeduplication.legacyOnly([legacy], messages: [message(senderId: owner)]) == [legacy])
        #expect(StoryReplyDeduplication.legacyOnly([legacy], messages: [message(body: "autre")]) == [legacy])
        #expect(StoryReplyDeduplication.legacyOnly([legacy], messages: [message(date: now.addingTimeInterval(121))]) == [legacy])
    }

    @Test func marquagePositionneValideUniquementSurUnePhotoClassique() throws {
        let id = UUID()
        let valid = PostPhotoTag(profileId: id, x: 0, y: 1)
        let invalid = PostPhotoTag(profileId: id, x: 1.01, y: 0.5)
        #expect(valid.isNormalized)
        #expect(!invalid.isNormalized)
        let payload = try JSONEncoder().encode(PostPhotoTagTextArray(tags: [valid], preservingOpaqueValues: ["legacy:opaque"]))
        let values = try #require(JSONSerialization.jsonObject(with: payload) as? [String])
        #expect(values.count == 2)
        #expect(values[0] == "legacy:opaque")
        let object = try #require(JSONSerialization.jsonObject(with: Data(values[1].utf8)) as? [String: Any])
        #expect(object["profile_id"] as? String == id.uuidString)
        let decoded = try JSONDecoder().decode(PostPhotoTagTextArray.self, from: payload)
        #expect(decoded.positionedTags == [valid])
        #expect(decoded.opaqueValues == ["legacy:opaque"])
        let edited = decoded.replacingPositionedTags(with: [])
        let preserved = try JSONDecoder().decode([String].self, from: JSONEncoder().encode(edited))
        #expect(preserved == ["legacy:opaque"])
    }

    @Test func mentionsAssocieesAuxProfilsExactementSelectionnes() {
        let alice = UUID()
        let aliceTwo = UUID()
        let selected = ["alice": alice, "alice2": aliceTwo]
        let actual = MentionSelection.resolve("@Alice @alice2 @alice @missing", selectedProfiles: ["alice": alice])
        #expect(actual == [ResolvedMention(username: "alice", profileId: alice)])
        let bothSelected = MentionSelection.resolve("@alice2 puis @alice", selectedProfiles: selected)
        #expect(Set(bothSelected.map(\.profileId)) == Set([alice, aliceTwo]))
    }

    @Test func dureePhotoBorneesEtModeManuelDistinctDeLaVideo() {
        #expect(StoryPhotoDurationPolicy.choices == [0, 5, 10, 15])
        #expect(StoryPhotoDurationPolicy.normalized(nil) == 5)
        #expect(StoryPhotoDurationPolicy.normalized(-4) == 0)
        #expect(StoryPhotoDurationPolicy.normalized(18) == 15)
        #expect(StoryPhotoDurationPolicy.normalized(nil) == 5) // historical NULL photo timing
        #expect(StoryPhotoDurationPolicy.normalized(0) == 0) // manual advance
        #expect(StoryPhotoDurationPolicy.isManual(kind: "photo", duration: 0))
        #expect(!StoryPhotoDurationPolicy.isManual(kind: "video", duration: 0))
        #expect(!StoryPhotoDurationPolicy.isManual(kind: "photo", duration: 5))
    }

    @MainActor
    @Test func brouillonsStoryPersistesParCompteEtEffacablesApresEnvoi() {
        let account = UUID()
        let otherAccount = UUID()
        let story = UUID()
        StoryReplyDraftStore.save([story: "réponse conservée"], accountId: account)
        #expect(StoryReplyDraftStore.load(accountId: account)[story] == "réponse conservée")
        #expect(StoryReplyDraftStore.load(accountId: otherAccount)[story] == nil)
        StoryReplyDraftStore.save([:], accountId: account)
        #expect(StoryReplyDraftStore.load(accountId: account).isEmpty)
    }
}

extension Build51FocusedTests {
    @Test func repliCompatibiliteStoryNeContourneJamaisUnePermission() {
        #expect(ServerFeature.isMissingColumn("Could not find the 'story_id' column in the schema cache", column: "story_id"))
        #expect(ServerFeature.isMissingColumn("column story_id does not exist (42703)", column: "story_id"))
        #expect(!ServerFeature.isMissingColumn("permission denied for column story_id", column: "story_id"))
        #expect(!ServerFeature.isMissingColumn("HTTP 403 story_id forbidden", column: "story_id"))
        #expect(!ServerFeature.isMissingColumn("Could not find the 'media_path' column", column: "story_id"))
    }
}

extension Build51FocusedTests {
    @MainActor
    @Test func brouillonVocalStoryEstCopieEtSupprimeParStory() throws {
        let account = UUID()
        let story = UUID()
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("build51-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: source) }
        try Data([0x4D, 0x34, 0x41]).write(to: source)
        StoryReplyDraftStore.saveAudio(source, accountId: account, storyId: story)
        let saved = try #require(StoryReplyDraftStore.audioURL(accountId: account, storyId: story))
        #expect(try Data(contentsOf: saved) == Data([0x4D, 0x34, 0x41]))
        StoryReplyDraftStore.saveAudio(Data([0x01, 0x02]), accountId: account, storyId: story)
        #expect(try Data(contentsOf: saved) == Data([0x01, 0x02]))
        StoryReplyDraftStore.removeAudio(accountId: account, storyId: story)
        #expect(StoryReplyDraftStore.audioURL(accountId: account, storyId: story) == nil)
    }
}
