# Build 51 — iPhone integration plan (real-device only)

This plan is not a substitute for a signed iOS build or real calls. No app build, TestFlight upload, or device test has been run. Execute only after the owner approves a test build and the Build 51 SQL migrations are reviewed/applied to the designated **non-production** test Supabase project.

## Required setup

- Two physical iPhones (A and B), supported iOS versions, distinct test accounts, and a clean install of the same signed NovaMeet test build.
- Verify the target app and bundle ID before launch: NovaMeet, `app.rork.vfshalqd7dzrrfyc7qzi1` (never NovaPlaza/NovaControl).
- Separate, approved test Supabase project with Build 51 migrations applied; never use production credentials for this protocol.
- APNs test configuration and registered device tokens if push delivery is being tested. Keep private keys out of this repository/logs.
- Network controls: stable Wi‑Fi, cellular-only, Wi‑Fi↔cellular switch, and a brief airplane-mode interruption.
- Capture app console logs, APNs result, and before/after DB rows. Redact account IDs/tokens from shared logs.

## Stories, DM delivery, push, and multi-device state

1. Account A posts a currently-visible photo Story; B opens it. Send one text response and one 2–5 second voice response.
2. Expected: each is a single `messages` row in the exact A↔B direct conversation with the originating `story_id`; audio row has `media_kind='audio'`, private bucket/path, and duration. `story_reply_drafts` for that Story is cleared only after successful insertion.
3. Expected: both chat timelines show a Story preview; each recipient gets the message notification/push according to their notification preferences. Tap the push and verify it opens the exact conversation; open the chat on a second device for the same account and verify synchronization.
4. Background/lock B before sending; verify the notification reaches the registered device and tapping it opens the conversation. Repeat with `notify_messages` disabled and confirm the expected silent/no-alert policy.
5. Set the server feature migration absent only in a disposable local schema: the client must show the explicit migration-required error, remove the uploaded orphan object, and **must not** create an unlinked fallback DM. Restore migration and confirm success.
6. Verify expired, inaccessible, blocked, group-chat, forged-Story-ID, and self-Story replies are rejected by RLS/trigger policy (do not attempt destructive testing with real user accounts).

## Delete for everyone / secure audio cleanup

1. Send a text message, photo, voice message, video with thumbnail, shared-post message, and a Story-linked voice reply. For each sender-owned message, choose “Supprimer pour tout le monde”.
2. Expected order: Storage confirms deletion of every sender-owned private object (video plus thumbnail) before the owner-checked `retract_message` RPC clears body/media URL/path/bucket/kind/thumb/duration/shared-post, sets `retracted_at`, retains Story context where present, and updates the last-message preview.
3. Verify the receiver's open chat and a second device refresh to “Message supprimé”; no player/preview/object remains. Confirm the old private objects cannot be downloaded after deletion and the RPC retry is idempotent after a simulated lost response.
4. Verify another participant cannot retract it, a non-owner cannot delete the sender's object, and a Storage failure leaves the message row intact and offers a retry rather than reporting success. Separately force both RPC attempts to fail after Storage succeeded: the UI must show failure (not success), retain the row for retry, and a subsequent attempt must complete the tombstone.

## Voice comments on posts and Stories

1. On an allowed public post, add text and voice comments, preview a recording before sending, play it as another permitted viewer, then delete it as the author and (for post comments) as the post owner.
2. Repeat on an active Story using the distinct Story discussion button; confirm the comment is not sent to DM and is not represented as a Story reply.
3. Verify a notification with `kind='story_comment'` routes the Story owner to the exact discussion. Open the discussion on a second device and confirm realtime synchronization.
4. Test private/friends/close-friends audiences, expiry, blocks in both directions, unauthorized audio paths, and a stranger's signed URL. Only authorized viewers should read audio. If Storage deletion fails, the row must remain for retry.

## Photo Story timing and tags

1. Publish photo Stories with manual/0, 5, 10, and 15 seconds. Manual must remain until an explicit tap/advance; timed photos advance at the selected duration. Verify video Stories retain their existing duration/trim behavior and reject duration 0.
2. Publish a classic photo with a selected profile tag. Verify arbitrary unselected IDs, self-tags, blocked users, out-of-range coordinates, and video/photo-carousel position tags are rejected.
3. In a 1:1, portrait, landscape, and Fill/cropped presentation, confirm the visual tag remains anchored to the same source-image position. Tap it and confirm the exact tagged profile opens.
4. From the post owner menu, add a tag, move it, remove it, save, reload the feed on both devices, and verify the selected-UUID/mention relationship updates without creating a relation for a similar unselected username.

## Game history

1. Complete a solo Snake/2048/Memory/Quiz game, a 1v1 classic match, and a multiplayer Quiz room; play a rematch in the same room.
2. Verify one history row per finished round, preserved Quiz questions/choices/points, final board/moves, participant scores, and increasing room sequence on rematch. Refresh on a second device.
3. Verify participant RLS allows each player to see the row and an unrelated account sees none. Compare pre-migration finished matches/rooms against backfilled rows; record that overwritten historical rematches cannot be reconstructed.

## CallKit, WebRTC, and LIVE

1. A calls B with screen open; accept/decline from the app and from the native CallKit UI. Verify one active call, correct audio route/mute/video controls, and exact hangup/call-history state.
2. Accept while the app is backgrounded/locked; test speaker, receiver, wired/Bluetooth route changes, screen lock/unlock, app switching, and a call while another audio session exists.
3. While connected, switch Wi‑Fi→cellular, cellular→Wi‑Fi, and briefly enable airplane mode. Verify bounded ICE restart attempts, recovery without duplicate calls, or a clean terminal failure without stuck CallKit UI.
4. Repeat for LIVE host, guest, and co-host: background/lock, camera/mic interruption, Wi‑Fi↔cellular, a short outage, reconnecting labels, and peer removal after the disconnect grace period.
5. Record call/live IDs, ICE state transitions, reconnect duration, signal rows, APNs delivery, battery/thermal behavior, and device/iOS versions. No results should be marked PASS until physically observed.

## Additional Build 51 coverage before sign-off

- **Draft durability and account isolation:** save a Story text draft, then a voice draft; force-quit and reopen; verify same-account restoration on device A and cross-device restoration on B. Sign into a second test account and confirm neither text nor audio draft is visible. Simulate upload/send failure: draft must remain retryable; after confirmed send, server draft is cleared and local audio is removed.
- **Story and DM transport boundaries:** verify a new Story reply creates exactly one DM message (not a second `story_replies` row), has the correct `story_id`, and appears only in the exact two-person direct conversation. Check migration-missing behavior in a disposable local stack: visible actionable error, no fallback unlinked DM, and uploaded orphan audio cleanup.
- **Comment deletion recovery:** force a Storage-delete failure and a later RPC failure separately. No UI may claim success while a DB row remains. Verify retry behavior and ensure no audio is still downloadable after Storage deletion. Inspect the row and object state after each failure.
- **Photo tags to profile:** tap each saved tag on the feed and open the exact profile; also test the edit sheet with zero tags, add/move/remove, cancel, failed save, and successful save followed by relaunch. Confirm the caption mention list is not accidentally erased when position tags are edited.
- **History edge cases:** include a draw, timeout/leave termination, duplicate/retried solo recording, and same-room rematch sequence. Validate each participant's result and that a nonparticipant sees no row. Compare only data that existed before the test; a previous overwritten room state is not recoverable.
- **Build matrix:** record the exact Xcode version, build configuration, simulator/device model, iOS version, worktree identifier (do not create a commit), and every skipped test. Do not mark any item PASS without the observation and artifact/log that supports it.

## Safety boundary

This plan is for an isolated local Supabase stack or another specifically approved non-production environment only. The current repository has no `supabase/config.toml` / turnkey full local Supabase project. The local PostgreSQL fixture harness is not a substitute for Auth, Storage, Realtime, Edge Functions, APNs, or a device run. Do not apply any draft migration to a hosted Supabase project, production or otherwise, without explicit owner authorization. No migration runner should automatically pick up `backend/migrations-drafts/`.
