#!/usr/bin/env python3
"""Source-contract checks for Build 51 changes. No Swift/Postgres/Supabase execution."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

def read(path: str) -> str:
    return (ROOT / path).read_text()

composer = read("ios-novameet/NovaMeet/Create/ComposerView.swift")
models = read("ios-novameet/NovaMeet/Core/Models.swift")
mentions_sql = read("backend/migrations-proposed/56_selected_mentions.sql")
mentions_test = read("backend/tests/build51_selected_mentions.sql")
assert "API.searchProfiles(query)" in composer
assert "selectedMentionProfiles[profile.username.lowercased()] = profile.id" in composer
assert "MentionSelection.resolve(text, selectedProfiles: selectedMentionProfiles)" in composer
assert "taggedProfileIds: allSelectedIds" in composer
assert "taggedProfileIds = \"tagged_profile_ids\"" in models
assert "p.id = ANY(COALESCE(NEW.tagged_profile_ids" in mentions_sql
assert "regexp_matches(" in mentions_sql and "ON CONFLICT (post_id, mentioned_user_id) DO NOTHING" in mentions_sql
assert "similar but unselected profile was linked" in mentions_test
assert "selected account; got %" in mentions_test
assert "posts_photo_tags_guard" in mentions_sql and "photo_tags" in mentions_sql
assert "column_name='tagged_profile_ids'" in mentions_sql and "photo_tags is an existing production column" in mentions_sql
assert "udt_name='_text'" in mentions_sql and "is_nullable='NO'" in mentions_sql
assert "try_parse_photo_tag_text(text)" in mentions_sql and "FOREACH raw_tag IN ARRAY" in mentions_sql
assert "GRANT UPDATE (tagged_profile_ids)" in mentions_sql
assert "jsonb_typeof(NEW.photo_tags)" not in mentions_sql and "jsonb_array_elements(NEW.photo_tags)" not in mentions_sql
assert "GRANT INSERT (tagged_profile_ids)" in mentions_sql
assert "owner could not reposition a published photo tag" in mentions_test
assert "opaque historical text[] entry" in mentions_test and "legacy-kept" in mentions_test
assert "removing a published photo tag" in mentions_test
assert "EditPhotoTagsSheet" in read("ios-novameet/NovaMeet/Shared/PostCard.swift")
assert "Modifier les marquages photo" in read("ios-novameet/NovaMeet/Shared/PostCard.swift")
assert "updatePhotoTags" in read("ios-novameet/NovaMeet/Core/API.swift")
assert "PostPhotoTagTextArray" in models and "PostPhotoTagTextArray(tags: [valid]" in read("ios-novameet/NovaMeetTests/NovaMeetTests.swift")
assert "photoTags = \"photo_tags\"" in models
assert "pid IS NULL OR x IS NULL OR y IS NULL" in mentions_sql
assert "tagged_profile_ids <> '{}'::uuid[]" in read("backend/migrations-proposed/56_selected_mentions.rollback.sql")
assert "photo-position tag was not linked" in mentions_test and "video post must not accept direct photo-position tags" in mentions_test
assert "missing coordinate must be rejected" in mentions_test and "unselected profile must be rejected" in mentions_test
composer = read("ios-novameet/NovaMeet/Create/ComposerView.swift")
post_card = read("ios-novameet/NovaMeet/Shared/PostCard.swift")
assert "photoTaggingSection" in composer and "placePhotoTag" in composer and "photoTags: PostPhotoTagTextArray(tags: kind ==" in composer
assert "PhotoTagPlacement.coordinates" in composer and "PhotoTagPlacement.point" in post_card and "router.push(.profile(profile.id))" in post_card
assert "marquagePositionneValideUniquementSurUnePhotoClassique" in read("ios-novameet/NovaMeetTests/NovaMeetTests.swift")
assert "photoTagCoordinatesRespectFitAndFillCropping" in read("ios-novameet/NovaMeetTests/NovaMeetTests.swift")
assert "enum PhotoTagPlacement" in models and "PhotoTagPlacement.coordinates" in composer
print("PASS: mention selection flows from profile ID selection to DB relation and targeted SQL regression cases")

viewer = read("ios-novameet/NovaMeet/Home/StoryViewer.swift")
draft_logic = read("ios-novameet/NovaMeet/Shared/StoryReplyDraft.swift")
store = read("ios-novameet/NovaMeet/Shared/StoryReplyDraftStore.swift")
unit = read("ios-novameet/NovaMeetTests/NovaMeetTests.swift")
reply_api = read("ios-novameet/NovaMeet/Core/API.swift")
assert "StoryReplyDraftStore.load(accountId: accountId)" in viewer
assert "StoryReplyDraftStore.save(replyDrafts, accountId: accountId)" in viewer
assert "StoryReplyDraftStore.saveAudio(file, accountId: accountId, storyId: storyId)" in viewer
assert "API.fetchStoryReplyDraft(story: storyId)" in viewer and "API.saveStoryReplyDraft(story: storyId, body: body)" in viewer
assert "API.saveStoryReplyAudioDraft" in viewer and "API.downloadStoryReplyDraftAudio" in viewer
assert 'subfolder: "story-drafts"' in reply_api and "download(path: path)" in reply_api
assert "StoryReplyDraftStoragePath.isOwnerPath" in reply_api and "cheminAudioBrouillonResteDansLeDossierPriveDuCompte" in unit
assert "brouillonVocalServeurDecodeCheminEtDuree" in unit and "deduplicationStoryNeMasqueQueLeMessageLieEquivalent" in unit
assert "upsertTexteEffaceExplicitementUnAncienCheminAudio" in unit and "container.encode(audioPath, forKey: .audioPath)" in read("ios-novameet/NovaMeet/Core/Models.swift")
private_storage = read("backend/migrations-audit/03_private_media.sql")
assert 'CREATE POLICY "private media read authorized"' in private_storage
assert "(storage.foldername(name))[1] = auth.uid()::text" in private_storage
assert "split_part(audio_path, '/', 1) = user_id::text" in read("backend/migrations-proposed/57_story_conversation_replies.sql")
assert "completeUntilFirstUserAuthentication" in store
assert "brouillonsStoryPersistesParCompteEtEffacablesApresEnvoi" in unit
assert "brouillonVocalStoryEstCopieEtSupprimeParStory" in unit
print("PASS: local text/audio drafts persist per account; text sync client path and XCTest cases are present")

reply_api = read("ios-novameet/NovaMeet/Core/API.swift")
chat = read("ios-novameet/NovaMeet/Messages/ChatView.swift")
preview = read("ios-novameet/NovaMeet/Messages/StoryReplyPreview.swift")
reply_migration = read("backend/migrations-proposed/57_story_conversation_replies.sql")
reply_sql_test = read("backend/tests/build51_story_conversation_replies.sql")
assert "storyReplies(storyOwner: UUID, replier: UUID)" in reply_api
assert "replyWithAudioToStory" in reply_api and "storyId: story" in reply_api
assert 'ServerFeature.isMissingColumn(detail, column: "story_id")' in reply_api
assert 'Réponse à une story :' in reply_api
assert 'Réponse vocale à une story' in reply_api
assert "Réponse à votre story :" not in reply_api
assert "Réponse vocale à votre story\", mediaPath" not in reply_api
assert "retractStoryVoiceReply" in reply_api and "retract_message" in reply_api
assert "Retrying this owner-checked RPC is safe" in reply_api
assert "Idempotent retry covers a lost response after commit" in reply_api
assert "isOwnedDMPath" in read("ios-novameet/NovaMeet/Shared/StoryReplyDraft.swift")
assert "storyReplyDMDeletionRejectsForeignAndEscapingStoragePaths" in read("ios-novameet/NovaMeetTests/NovaMeetTests.swift")
assert "retracted_at" in read("ios-novameet/NovaMeet/Core/Models.swift")
assert "messagePendingRetraction" in chat and "Supprimer pour tout le monde" in chat
assert "refreshMessageStates" in chat and "messageUpdates" in chat
assert reply_api.count("await pushConversation(conversation)") >= 2
assert "legacyStoryReplyBubble" in chat and "StoryReplyPreview(storyId: reply.storyId, senderName:" in chat
assert "StoryReplyPreview(storyId: storyId, senderName:" in chat and "API.story(storyId)" in preview
assert "canonical messages row" in reply_migration
assert "story_owner_id" in reply_migration and "guard_message_story_context" in reply_migration
assert "story_reply_drafts" in reply_migration and "own update" in reply_migration
assert "story linked DM participants read" in reply_migration and "linked conversation participant cannot read expired Story preview" in reply_sql_test
assert "legacy reply DM participants cannot read its expired Story preview" in reply_sql_test and "legacy-linked expired Story preview" in reply_sql_test
assert "Migration-46 replies have no canonical message row" in reply_migration
assert "listenLegacyStoryReplies" in chat and "story_replies" in chat
assert "deduplicatedLegacyStoryReplies" in chat and "StoryReplyDeduplication.legacyOnly" in chat
assert "timeIntervalSince(reply.createdAt)) <= tolerance" in draft_logic
assert "unrelated conversation Story link should be rejected" in reply_sql_test
assert "one text and one audio canonical conversation message" in reply_sql_test
print("PASS: new Story text/voice replies use direct messages; legacy rows have an access path and targeted SQL cases")

comments_api = read("ios-novameet/NovaMeet/Core/API.swift")
comments_ui = read("ios-novameet/NovaMeet/Shared/CommentsSheet.swift")
comments_migration = read("backend/migrations-proposed/58_post_voice_comments.sql")
comments_sql_test = read("backend/tests/build51_post_voice_comments.sql")
assert "addVoiceComment" in comments_api and "media_path,media_bucket,media_duration" in comments_api
assert "VoiceCommentPlayer" in comments_ui and "sendVoiceComment" in comments_ui
assert "addVoiceStoryComment" in read("ios-novameet/NovaMeet/Core/API.swift")
assert "StoryCommentsSheet" in read("ios-novameet/NovaMeet/Home/StoryViewer.swift")
assert "StoryCommentsSheet" in read("ios-novameet/NovaMeet/App/Navigation.swift")
assert "story_comments" in read("backend/migrations-proposed/59_story_comments.sql")
assert "story_comment_id" in read("backend/migrations-proposed/59_story_comments.sql")
assert "return .storyComments(storyId)" in read("ios-novameet/NovaMeet/Discover/NotificationsView.swift")
assert "removeRequired" in read("ios-novameet/NovaMeet/Core/Media.swift")
retract_start = reply_api.index("static func retractMessage(_ message: Message)")
retract = reply_api[retract_start:reply_api.index("/// Compatibility guard for the Story-specific action", retract_start)]
assert retract.index("removeRequired") < retract.index('rpc("retract_message"')
assert "StoryReplyDraftStoragePath.isOwnedDMPath" in retract and "mediaThumbPath" in retract
assert "retractStoryVoiceReply" in reply_api and "static func retractMessage(_ message: Message)" in reply_api
assert "API.retractMessage(message)" in chat
assert "if mine {" in chat and "Supprimer ce message ?" in chat
assert "media_thumb_path IS NOT NULL" in read("backend/tests/build51_message_retraction_cleanup.sql")
assert "comments_voice_media_owner_check" in comments_migration and "private post comment audio read" in comments_migration
assert "notify_comments" in comments_sql_test and "standard comment notification" in comments_sql_test
assert "commentaireVocalDecodeEtConstruitUnMediaPrive" in unit
print("PASS: post voice comment UI/API, owner-only upload path, media read policy and notification regression artifacts are present")

duration = read("ios-novameet/NovaMeet/Shared/StoryReplyDraft.swift")
panel = read("ios-novameet/NovaMeet/Camera/StoryMusic.swift")
publisher = read("ios-novameet/NovaMeet/Camera/StoryPublisher.swift")
duration_sql = read("backend/migrations-proposed/60_story_photo_duration.sql")
duration_test = read("backend/tests/build51_story_photo_duration.sql")
assert "static let choices: [Double] = [0, 5, 10, 15]" in duration
assert "StoryPhotoDurationPolicy.isManual(kind: story.kind, duration: duration)" in viewer
assert 'Text(seconds == 0 ? "Manuel"' in panel
assert "StoryPhotoDurationPolicy.normalized(extras.photoSeconds)" in publisher
# This draft adds a separate photo_display_seconds check and deliberately leaves
# the existing duration_seconds / stories_music_check constraint untouched.
assert "ADD CONSTRAINT stories_photo_display_seconds_check" in duration_sql
assert "kind='photo' AND photo_display_seconds BETWEEN 0 AND 15" in duration_sql
assert "stories_music_check" in duration_sql and "duration_seconds" in duration_sql
assert "ALTER COLUMN duration_seconds" not in duration_sql
photo_check = duration_sql.split("ADD CONSTRAINT stories_photo_display_seconds_check", 1)[1].split("GRANT INSERT", 1)[0]
assert "duration_seconds" not in photo_check
assert "photo_display_seconds 16 should have failed" in duration_test and "legacy video duration_seconds 0 should have failed" in duration_test
assert "dureePhotoBorneesEtModeManuelDistinctDeLaVideo" in unit
print("PASS: photo-only manual duration path is wired; video range preserved; SQL and XCTest regressions are present")

history_sql = read("backend/migrations-proposed/61_game_history.sql")
history_rollback = read("backend/migrations-proposed/61_game_history.rollback.sql")
history_test = read("backend/tests/build51_game_history.sql")
history_api = read("ios-novameet/NovaMeet/Games/OnlineGames.swift")
history_ui = read("ios-novameet/NovaMeet/Games/GameHistoryView.swift")
assert "CREATE TABLE public.game_history" in history_sql and "(SELECT auth.uid()) = ANY(participants)" in history_sql
assert "record_solo_game_history" in history_sql and "recordSoloGame" in history_api
assert "quizQuestionsHistory" in read("ios-novameet/NovaMeet/Games/QuizGame.swift") and "categoryKey" in read("ios-novameet/NovaMeet/Games/GameData.swift")
assert "archive_game_match_history" in history_sql and "archive_game_room_history" in history_sql
assert "capture_classic_game_move" in history_sql and "detail_data := '{}'::jsonb" in history_sql
assert "ON CONFLICT (source_kind, source_id, sequence) DO NOTHING" in history_sql
assert "contains archived rows" in history_rollback and "DROP TABLE public.game_history" in history_rollback
assert "CREATE FUNCTION public.capture_classic_game_move" in history_sql and "game history trigger collision" in history_sql
assert "media_duration IS NOT NULL AND media_duration BETWEEN 0.5 AND 60" in comments_migration
story_comments_sql = read("backend/migrations-proposed/59_story_comments.sql")
assert "media_duration IS NOT NULL AND media_duration BETWEEN 0.5 AND 60" in story_comments_sql
assert "Story voice comment with NULL duration should be rejected" in read("backend/tests/build51_story_comments.sql")
assert "voice comment with NULL duration should be rejected" in comments_sql_test
backend_types = read("backend/types.ts")
notifications_types = backend_types[backend_types.index("      notifications: {"):backend_types.index("      nova_coin_ledger: {")]
assert "story_id: string | null" in notifications_types and "story_comment_id: string | null" in notifications_types
assert '      story_comments: {' in backend_types and 'foreignKeyName: "story_comments_story_id_fkey"' in backend_types
assert "static func gameHistory(game: String? = nil" in history_api and "game_history" in history_api
assert "Historique des parties" in history_ui and "Bonne réponse" in history_ui and "quizDifficulty" in history_ui
assert "historiqueJeuDecodeResultatEtDetailQuiz" in unit
assert "unrelated account can read game history" in history_test and "classic match result/move archive incorrect" in history_test
assert "solo result was not persisted" in history_test and "record_solo_game_history" in history_test
print("PASS: per-participant game history persistence, RLS, Quiz details, and iOS history presentation contracts are present")

calls = read("ios-novameet/NovaMeet/Calls/CallManager.swift")
rtc = read("ios-novameet/NovaMeet/Calls/WebRTCClient.swift")
assert "scheduleIceRestartIfNeeded" in calls and "iceRestartAttempts < 2" in calls
assert "makeIceRestartOffer" in rtc and '"IceRestart": kRTCMediaConstraintsValueTrue' in rtc
print("PASS: outgoing call ICE reconnection gets bounded restart attempts before the existing disconnect timeout")

# Build 52 compatibility regressions: legacy Storage URLs, optional server columns, and LIVE entry.
media = read("ios-novameet/NovaMeet/Core/PrivateMedia.swift")
api = read("ios-novameet/NovaMeet/Core/API.swift")
models = read("ios-novameet/NovaMeet/Core/Models.swift")
root = read("ios-novameet/NovaMeet/App/RootView.swift")
live = read("ios-novameet/NovaMeet/Live/LiveHubView.swift")
assert "storageURLParts" in media and "createSignedURL(path: path" in media
assert "urlBucket" not in media and "encoded?.bucket ?? bucket" in media
assert "tagged_profile_ids" not in api.split("static let postColumns =", 1)[1].split("\n", 1)[0]
assert "ServerFeature.isMissingColumn(detail, column: \"tagged_profile_ids\")" in api
assert "photo_display_seconds" in api and "story_owner_id" in api
assert "story_replies_story_id_fkey!inner(user_id)" in api
assert "MediaRef.legacy(bucket: mediaBucket, path: mediaPath, url: mediaUrl)" in models
assert "item(.live, title: \"LIVE\"" in root and 'Text("Aucun live disponible")' in live
assert "ancienneURLPriveeEstReconstruiteEnCheminSignable" in unit
assert "urlPriveeAncienneCorrigeUnBucketParDefaut" in unit
assert "objectPath, publicURL: url" in media and "ancienneURLSigneeDuBucketPublicRecupereLeCheminApresExpiration" in unit
assert "getPublicURL(path: path)" in media
profile_api = api[api.index("static func posts(by user:"):api.index("/// One post, or nil")]
profile_view = read("ios-novameet/NovaMeet/Profile/ProfileViews.swift")
collab_api = read("ios-novameet/NovaMeet/Profile/SocialFinish.swift")
assert ".range(from: start, to: start + limit - 1)" in profile_api
assert "profilePostOffset += own.count" in profile_view and "loadMoreProfileContent()" in profile_view
assert "beforeId: UUID? = nil" in api and "id.lt.\\(cursorId.uuidString)" in api
assert "while visible.count < limit" in api and "order(\"id\", ascending: false)" in api
assert ".range(from: start, to: start + limit - 1)" in collab_api
print("PASS: legacy Storage URLs remain recoverable and profile/collaboration posts are paginated beyond the old 60-row cap")
print("PASS: Build 52 legacy media, optional-column compatibility, Story fallback, and persistent LIVE entry contracts are present")

live_capacity = read("backend/migrations-proposed/63_live_six_guests.sql")
live_upgrade = read("backend/migrations-proposed/64_live_invitations_six_guests.sql")
live_api = read("ios-novameet/NovaMeet/Live/LiveEngine.swift")
live_hub = read("ios-novameet/NovaMeet/Live/LiveHubView.swift")
live_room = read("ios-novameet/NovaMeet/Live/LiveRoomView.swift")
notifications = read("ios-novameet/NovaMeet/Discover/NotificationsView.swift")
root_view = read("ios-novameet/NovaMeet/App/RootView.swift")
push_edge = read("backend/functions/push/index.ts")
assert "coalesce(cardinality(p_cohost_ids), 0) > 6" in live_capacity
assert "live_cohost_count(p_live, p_user) >= 6" in live_upgrade
assert "live_cohost_count(r.live_id, me) >= 6" in live_upgrade
assert "notifications_kind_check" in live_upgrade and "'live_invite'" in live_upgrade
assert "pendingLiveInvitations" in live_api and "respond_live_invitation" in live_api and "invite_to_live" in live_api
assert "guests.count < 6" in live_hub and "Inviter comme commentateur" in live_room
assert "API.inviteToLive(liveId" in live_room and "API.respondToLiveInvitation" in live_hub
assert 'case "live_invite":' in notifications and 'router.popToRoot(.live)' in notifications
assert 'case "live_invite":' in root_view and 'live_invitation_id' in push_edge
assert "notifyLiveCohostInvitations(live.id)" in live_hub and "live_cohost_live_id" in push_edge
print("PASS: LIVE seven-broadcaster capacity proposals, voluntary invitations, and push/in-app routes are present")
workflow = read(".github/workflows/ios-build.yml")
assert "workflow_dispatch:" in workflow and "xcodebuild test" in workflow
assert "-only-testing:" not in workflow and "build-tests.log" in workflow
unit_step = workflow[workflow.index("- name: Tests unitaires complets"):workflow.index("- name: Journaux en artefact")]
assert "continue-on-error" not in unit_step and "exit 0" not in unit_step
assert "Aucun simulateur iPhone disponible" in unit_step and "exit 1" in unit_step
assert "continue-on-error:" not in workflow and "exit 0" not in workflow
assert "github.event_name == 'workflow_dispatch' && inputs.submit_testflight" in workflow
assert "verify_app_store_build.py" in workflow and "APPLE_BUILD_CONFIRMED" in workflow
assert "Aucune IPA n'a été créée" in workflow
assert "python3 ci/local-pg/test_build51_sources.py" in workflow
assert "apple-confirmation.log" in workflow
print("PASS: full XCTest, Release/IPA, and Apple confirmation gates fail closed; TestFlight upload is manual-only")
