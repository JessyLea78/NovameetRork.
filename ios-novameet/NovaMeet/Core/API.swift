import Foundation
import Supabase

nonisolated struct SavedRow: Decodable, Sendable { let post: Post? }
nonisolated struct PostIdRow: Decodable, Sendable {
    let postId: UUID
    enum CodingKeys: String, CodingKey { case postId = "post_id" }
}
nonisolated struct FollowingIdRow: Decodable, Sendable {
    let followingId: UUID
    enum CodingKeys: String, CodingKey { case followingId = "following_id" }
}

/// Every data call the app makes. All errors bubble up to the UI unchanged (shown via `friendlyMessage`).
enum API {
    static var db: SupabaseClient { Supa.client }
    /// Colonnes utiles uniquement (modèles Decodable vérifiés un par un) : Profile exige
    /// id/username/show_location/is_private/is_verified/created_at non optionnels, le reste
    /// couvre tous les champs optionnels lus par l'app. Post exige ses compteurs/hashtags/
    /// visibilité ; `tagged_usernames` et autres colonnes serveur inutilisées ne sont plus ramenées.
    static let profileSelect = "id,username,first_name,last_name,display_name,bio,avatar_url,banner_url,country,city,language,timezone,spoken_languages,learning_languages,profile_music,show_location,is_private,is_verified,invisible,created_at"
    static let postColumns = "id,user_id,kind,caption,media_url,media_path,media_bucket,hashtags,visibility,allow_download,like_count,comment_count,view_count,created_at,show_on_profile,media_fit,media_aspect,pinned_at,comments_policy,photo_tags"
    /// Explicit foreign key: likes/saves also link posts to profiles, so a bare `profiles(*)` is ambiguous (PGRST201).
    static let postSelect = "\(postColumns), author:profiles!posts_user_id_fkey(\(profileSelect))"

    static func me() throws -> UUID {
        guard let id = Supa.currentId else { throw NovaError("Session expirée. Reconnectez-vous.") }
        return id
    }

    static func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    // MARK: Posts

    /// Home feed: every post (photo, text, video) the database lets me see — public, friends-only
    /// for friends, private for me only. `show_on_profile` never hides a post from the feed.
    static func feed(limit: Int = 30, before: Date? = nil, beforeId: UUID? = nil) async throws -> [Post] {
        // Personnalisation du fil (feed_preferences) : mode following = abonnements uniquement,
        // hashtags masqués et profils cachés filtrés ; recent/for_you restent chronologiques.
        guard limit > 0 else { return [] }
        let prefs = try? await feedPrefs()
        var allowedUsers: Set<String>?
        if prefs?.mode == "following", let ids = try? await followingIds() {
            var allowed = Set(ids.map(\.uuidString))
            if let uid = Supa.currentId { allowed.insert(uid.uuidString) }
            allowedUsers = allowed
        }
        let muted = Set(prefs?.mutedHashtags.map { $0.lowercased() } ?? [])
        let hidden = Set(prefs?.hiddenProfiles ?? [])
        let needsClientFiltering = !muted.isEmpty || !hidden.isEmpty
        // Keep fetching deterministic pages until the requested number of visible posts is filled
        // or the server reaches the end. Hidden authors/tags must not truncate the public feed.
        let fetchLimit = needsClientFiltering ? min(max(limit * 3, 90), 300) : limit
        var cursorDate = before
        var cursorId = beforeId
        var visible: [Post] = []
        while visible.count < limit {
            var q = db.from("posts").select(postSelect)
            if let allowedUsers { q = q.in("user_id", values: Array(allowedUsers)) }
            if let cursorDate, let cursorId {
                let cursor = iso(cursorDate)
                q = q.or("created_at.lt.\(cursor),and(created_at.eq.\(cursor),id.lt.\(cursorId.uuidString))")
            } else if let cursorDate {
                q = q.lt("created_at", value: iso(cursorDate))
            }
            let page: [Post] = try await q.order("created_at", ascending: false).order("id", ascending: false)
                .limit(fetchLimit).execute().value
            if page.isEmpty { break }
            visible.append(contentsOf: page.filter {
                !hidden.contains($0.userId)
                    && Set($0.hashtags.map { $0.lowercased() }).isDisjoint(with: muted)
            })
            guard page.count == fetchLimit, let last = page.last else { break }
            cursorDate = last.createdAt
            cursorId = last.id
        }
        return Array(visible.prefix(limit))
    }

    /// Inner join on the author so posts can be filtered by the author's country.
    static let postSelectInner = "\(postColumns), author:profiles!posts_user_id_fkey!inner(\(profileSelect))"

    /// "Au-delà des frontières": posts whose author lives in another country than mine.
    static func borderlessFeed(excluding country: String, limit: Int = 30,
                               before: Date? = nil, beforeId: UUID? = nil) async throws -> [Post] {
        guard limit > 0 else { return [] }
        let prefs = try? await feedPrefs()
        let muted = Set(prefs?.mutedHashtags.map { $0.lowercased() } ?? [])
        let hidden = Set(prefs?.hiddenProfiles ?? [])
        let needsClientFiltering = !muted.isEmpty || !hidden.isEmpty
        let fetchLimit = needsClientFiltering ? min(max(limit * 3, 90), 300) : limit
        var cursorDate = before
        var cursorId = beforeId
        var visible: [Post] = []
        while visible.count < limit {
            var q = db.from("posts").select(postSelectInner).neq("kind", value: "video")
                .neq("author.country", value: country)
            if let cursorDate, let cursorId {
                let cursor = iso(cursorDate)
                q = q.or("created_at.lt.\(cursor),and(created_at.eq.\(cursor),id.lt.\(cursorId.uuidString))")
            } else if let cursorDate {
                q = q.lt("created_at", value: iso(cursorDate))
            }
            let page: [Post] = try await q.order("created_at", ascending: false).order("id", ascending: false)
                .limit(fetchLimit).execute().value
            if page.isEmpty { break }
            visible.append(contentsOf: page.filter {
                !hidden.contains($0.userId)
                    && Set($0.hashtags.map { $0.lowercased() }).isDisjoint(with: muted)
            })
            guard page.count == fetchLimit, let last = page.last else { break }
            cursorDate = last.createdAt
            cursorId = last.id
        }
        return Array(visible.prefix(limit))
    }

    static func posts(fromCountry country: String, limit: Int = 30) async throws -> [Post] {
        try await db.from("posts").select(postSelectInner).eq("author.country", value: country)
            .order("created_at", ascending: false).limit(limit).execute().value
    }

    static func videos(tag: String?, onlyFrom users: [UUID]?) async throws -> [Post] {
        var q = db.from("posts").select(postSelect).eq("kind", value: "video")
        if let tag { q = q.contains("hashtags", value: [tag]) }
        if let users {
            if users.isEmpty { return [] }
            q = q.in("user_id", values: users.map(\.uuidString))
        }
        return try await q.order("created_at", ascending: false).limit(40).execute().value
    }

    /// Profile grid. Other people only see posts the author chose to show on the profile;
    /// the author sees all of them (hidden ones are marked in the UI).
    /// One page of profile posts. The caller must continue until a short page is returned;
    /// the previous fixed limit silently hid older publications from profiles with >60 posts.
    static func posts(by user: UUID, offset: Int = 0, limit: Int = 60) async throws -> [Post] {
        guard limit > 0 else { return [] }
        var q = db.from("posts").select(postSelect).eq("user_id", value: user.uuidString)
        if user != (try? me()) { q = q.eq("show_on_profile", value: true) }
        let start = max(0, offset)
        return try await q.order("pinned_at", ascending: false, nullsFirst: false)
            .order("created_at", ascending: false).order("id", ascending: true)
            .range(from: start, to: start + limit - 1).execute().value
    }

    /// One post, or nil when it does not exist or I am not allowed to see it (RLS).
    static func post(_ id: UUID) async throws -> Post? {
        let rows: [Post] = try await db.from("posts").select(postSelect).eq("id", value: id.uuidString).limit(1).execute().value
        return rows.first
    }

    static func setShowOnProfile(_ post: UUID, _ on: Bool) async throws {
        try await db.from("posts").update(ShowOnProfileUpdate(showOnProfile: on))
            .eq("id", value: post.uuidString).eq("user_id", value: try me().uuidString).execute()
    }

    static func posts(hashtag: String) async throws -> [Post] {
        try await db.from("posts").select(postSelect).contains("hashtags", value: [hashtag])
            .order("created_at", ascending: false).limit(60).execute().value
    }

    static func searchPosts(_ text: String) async throws -> [Post] {
        try await db.from("posts").select(postSelect).ilike("caption", pattern: "%\(sanitize(text))%")
            .order("created_at", ascending: false).limit(30).execute().value
    }

    static func savedPosts() async throws -> [Post] {
        let rows: [SavedRow] = try await db.from("saves").select("post:posts(\(postSelect))")
            .eq("user_id", value: try me().uuidString)
            .order("created_at", ascending: false).limit(60).execute().value
        return rows.compactMap(\.post)
    }

    nonisolated struct IdRow: Decodable, Sendable { let id: UUID }

    @discardableResult
    static func createPost(_ insert: PostInsert) async throws -> UUID {
        let rows: [IdRow]
        do {
            rows = try await db.from("posts").insert(insert).select("id").execute().value
        } catch {
            let detail = ServerFeature.errorDetails(error)
            guard ServerFeature.isMissingColumn(detail, column: "tagged_profile_ids") else { throw error }
            // The existing photo_tags array already carries each photo tag's profile UUID.
            // Omit only this missing compatibility column; keep all media and other insert data.
            var compatible = insert
            compatible.taggedProfileIds = nil
            rows = try await db.from("posts").insert(compatible).select("id").execute().value
        }
        guard let id = rows.first?.id else { throw NovaError("La publication n'a pas pu être créée. Réessayez.") }
        return id
    }

    static func updatePhotoTags(post: UUID, taggedProfileIds: [UUID], photoTags: PostPhotoTagTextArray) async throws {
        let uid = try me()
        let positionedTags = photoTags.positionedTags
        guard taggedProfileIds.count <= 100, positionedTags.count <= 20,
              Set(taggedProfileIds).count == taggedProfileIds.count,
              Set(positionedTags.map(\.profileId)).count == positionedTags.count,
              positionedTags.allSatisfy(\.isNormalized),
              positionedTags.allSatisfy({ taggedProfileIds.contains($0.profileId) }) else {
            throw NovaError("Marquages photo invalides.")
        }
        let rows: [IdRow]
        do {
            rows = try await db.from("posts").update(PostPhotoTagsUpdate(taggedProfileIds: taggedProfileIds, photoTags: photoTags))
                .eq("id", value: post.uuidString).eq("user_id", value: uid.uuidString).eq("kind", value: "photo")
                .select("id").execute().value
        } catch {
            let detail = ServerFeature.errorDetails(error)
            guard ServerFeature.isMissingColumn(detail, column: "tagged_profile_ids") else { throw error }
            var compatible = PostPhotoTagsUpdate(taggedProfileIds: taggedProfileIds, photoTags: photoTags)
            compatible.taggedProfileIds = nil
            rows = try await db.from("posts").update(compatible)
                .eq("id", value: post.uuidString).eq("user_id", value: uid.uuidString).eq("kind", value: "photo")
                .select("id").execute().value
        }
        guard rows.first != nil else { throw NovaError("Publication introuvable ou marquages non modifiables.") }
    }

    /// Carousel items for many posts in ONE query (grouped by post id, ordered by position).
    static func postMedia(for ids: [UUID]) async throws -> [UUID: [PostMedia]] {
        guard !ids.isEmpty else { return [:] }
        let rows: [PostMedia] = try await db.from("post_media").select()
            .in("post_id", values: ids.map(\.uuidString)).order("position", ascending: true).limit(500).execute().value
        return Dictionary(grouping: rows) { $0.postId }
    }

    static func addPostMedia(_ items: [PostMediaInsert]) async throws {
        guard !items.isEmpty else { return }
        try await db.from("post_media").insert(items).execute()
    }

    static func deletePost(_ id: UUID) async throws {
        try await db.from("posts").delete().eq("id", value: id.uuidString).execute()
    }

    /// Épingle (ou désépingle) une de mes publications ; 3 maximum.
    static func setPinned(_ post: UUID, _ pinned: Bool) async throws {
        let uid = try me().uuidString
        if pinned {
            let n: [PostIdRow] = try await db.from("posts").select("id").eq("user_id", value: uid)
                .not("pinned_at", operator: .is, value: AnyJSON.null).execute().value
            if n.count >= 3 { throw NSError(domain: "pin", code: 1, userInfo: [NSLocalizedDescriptionKey: "Vous pouvez épingler 3 publications au maximum."]) }
        }
        try await db.from("posts").update(PinUpdate(pinnedAt: pinned ? Date() : nil))
            .eq("id", value: post.uuidString).eq("user_id", value: uid).execute()
    }

    /// Qui peut commenter : everyone, followers, mutuals, off (appliqué côté serveur par RLS).
    static func setCommentsPolicy(_ post: UUID, _ policy: String) async throws {
        try await db.from("posts").update(CommentsPolicyUpdate(commentsPolicy: policy))
            .eq("id", value: post.uuidString).eq("user_id", value: try me().uuidString).execute()
    }

    static func recordView(_ id: UUID) async {
        _ = try? await db.rpc("record_post_view", params: TargetParams(target: id)).execute()
    }

    static func likedIds(_ ids: [UUID]) async throws -> Set<UUID> {
        guard !ids.isEmpty else { return [] }
        let rows: [PostIdRow] = try await db.from("likes").select("post_id")
            .eq("user_id", value: try me().uuidString)
            .in("post_id", values: ids.map(\.uuidString)).execute().value
        return Set(rows.map(\.postId))
    }

    static func savedIds(_ ids: [UUID]) async throws -> Set<UUID> {
        guard !ids.isEmpty else { return [] }
        let rows: [PostIdRow] = try await db.from("saves").select("post_id")
            .eq("user_id", value: try me().uuidString)
            .in("post_id", values: ids.map(\.uuidString)).execute().value
        return Set(rows.map(\.postId))
    }

    static func setLike(_ post: UUID, on: Bool) async throws {
        let uid = try me()
        if on {
            try await db.from("likes").insert(UserPostPair(userId: uid, postId: post)).execute()
        } else {
            try await db.from("likes").delete().eq("user_id", value: uid.uuidString).eq("post_id", value: post.uuidString).execute()
        }
    }

    static func setSave(_ post: UUID, on: Bool) async throws {
        let uid = try me()
        if on {
            try await db.from("saves").insert(UserPostPair(userId: uid, postId: post)).execute()
        } else {
            try await db.from("saves").delete().eq("user_id", value: uid.uuidString).eq("post_id", value: post.uuidString).execute()
        }
    }

    // MARK: Comments

    // `profiles` est joignable depuis `comments` par plusieurs chemins : sans indication de
    // contrainte, PostgREST renvoie PGRST201 (« ambiguous embedding »). Même correctif que
    // pour les posts : on nomme la clé étrangère `comments_user_id_fkey`.
    private static var commentSelect: String {
        "id,post_id,user_id,body,created_at,parent_id,like_count,edited_at,media_path,media_bucket,media_duration, author:profiles!comments_user_id_fkey(\(profileSelect))"
    }
    private static var legacyCommentSelect: String {
        "id,post_id,user_id,body,created_at,parent_id,like_count,edited_at, author:profiles!comments_user_id_fkey(\(profileSelect))"
    }

    static func comments(_ post: UUID) async throws -> [Comment] {
        do {
            return try await db.from("comments").select(commentSelect).eq("post_id", value: post.uuidString)
                .order("created_at", ascending: true).limit(200).execute().value
        } catch {
            guard ServerFeature.isMissingColumn(String(describing: error), column: "media_path") else { throw error }
            return try await db.from("comments").select(legacyCommentSelect).eq("post_id", value: post.uuidString)
                .order("created_at", ascending: true).limit(200).execute().value
        }
    }

    static func comment(_ id: UUID) async throws -> Comment? {
        do {
            let rows: [Comment] = try await db.from("comments").select(commentSelect)
                .eq("id", value: id.uuidString).limit(1).execute().value
            return rows.first
        } catch {
            guard ServerFeature.isMissingColumn(String(describing: error), column: "media_path") else { throw error }
            let rows: [Comment] = try await db.from("comments").select(legacyCommentSelect)
                .eq("id", value: id.uuidString).limit(1).execute().value
            return rows.first
        }
    }

    static func addComment(_ post: UUID, body: String, parent: UUID? = nil) async throws {
        try await db.from("comments").insert(CommentInsert(postId: post, userId: try me(), body: body, parentId: parent)).execute()
    }

    /// Adds a voice comment to an ordinary post; audio is private and governed by post visibility.
    static func addVoiceComment(_ post: UUID, file: URL, duration: Double) async throws {
        let uid = try me()
        guard duration >= 0.5, duration <= 60 else { throw NovaError("Durée de commentaire vocal invalide.") }
        let data = try Data(contentsOf: file)
        guard !data.isEmpty, data.count <= 20 * 1024 * 1024 else { throw NovaError("Le commentaire vocal dépasse la taille autorisée.") }
        let uploaded = try await MediaService.upload(data: data, ext: "m4a", contentType: "audio/mp4",
                                                     isPrivate: true, subfolder: "comment-audio")
        do {
            try await db.from("comments").insert(CommentInsert(postId: post, userId: uid,
                body: "🎤 Commentaire vocal", mediaPath: uploaded.path,
                mediaBucket: uploaded.bucket, mediaDuration: duration)).execute()
        } catch {
            await MediaService.remove(MediaRef(bucket: uploaded.bucket, path: uploaded.path, publicURL: nil))
            throw error
        }
    }

    static func editComment(_ id: UUID, body: String) async throws {
        try await db.from("comments").update(CommentBodyUpdate(body: body))
            .eq("id", value: id.uuidString).eq("user_id", value: try me().uuidString).execute()
    }

    static func deleteComment(_ id: UUID) async throws {
        guard let root = try await comment(id) else { throw NovaError("Commentaire introuvable.") }
        let attached: [Comment]
        if root.parentId == nil {
            let all = try await comments(root.postId)
            attached = all.filter { $0.id == root.id || $0.parentId == root.id }
        } else {
            attached = [root]
        }
        // Do not cascade-delete DB rows when any referenced private recording could not be
        // removed; the author/owner can retry while the DB references still identify the object.
        for item in attached {
            if let ref = item.audio { try await MediaService.removeRequired(ref) }
        }
        do {
            try await db.from("comments").delete().eq("id", value: id.uuidString).execute()
        } catch {
            // A DELETE is idempotent: retry once if the server committed but the response was lost.
            try await Task.sleep(for: .milliseconds(350))
            try await db.from("comments").delete().eq("id", value: id.uuidString).execute()
        }
    }

    static func likedCommentIds(_ ids: [UUID]) async throws -> Set<UUID> {
        guard !ids.isEmpty else { return [] }
        let rows: [CommentLikeRow] = try await db.from("comment_likes").select("comment_id, user_id")
            .eq("user_id", value: try me().uuidString)
            .in("comment_id", values: ids.map(\.uuidString)).execute().value
        return Set(rows.map(\.commentId))
    }

    static func setCommentLike(_ comment: UUID, on: Bool) async throws {
        let uid = try me()
        if on {
            try await db.from("comment_likes").insert(CommentLikeRow(commentId: comment, userId: uid)).execute()
        } else {
            try await db.from("comment_likes").delete().eq("user_id", value: uid.uuidString).eq("comment_id", value: comment.uuidString).execute()
        }
    }

    static func reportComment(_ c: Comment, reason: String) async throws {
        try await db.from("reports").insert(CommentReportInsert(reporterId: try me(), targetUserId: c.userId, targetPostId: c.postId,
                                                                 targetCommentId: c.id, reason: "Commentaire : \(reason)")).execute()
    }

    // MARK: Stories

    private static func storySelect(includePhotoDisplaySeconds: Bool) -> String {
        let photoSeconds = includePhotoDisplaySeconds ? "photo_display_seconds," : ""
        return "id,user_id,media_url,media_path,media_bucket,kind,created_at,expires_at,music_url,music_path,music_title,music_start,music_volume,original_volume,duration_seconds,\(photoSeconds)clip_start, author:profiles!stories_user_id_fkey(\(profileSelect))"
    }

    static func activeStories() async throws -> [Story] {
        do {
            return try await db.from("stories").select(storySelect(includePhotoDisplaySeconds: true))
                .gt("expires_at", value: iso(Date()))
                .order("created_at", ascending: true).limit(200).execute().value
        } catch {
            let detail = ServerFeature.errorDetails(error)
            guard ServerFeature.isMissingColumn(detail, column: "photo_display_seconds") else { throw error }
            return try await db.from("stories").select(storySelect(includePhotoDisplaySeconds: false))
                .gt("expires_at", value: iso(Date()))
                .order("created_at", ascending: true).limit(200).execute().value
        }
    }

    static func addStory(_ insert: StoryInsert) async throws {
        do {
            try await db.from("stories").insert(insert).execute()
        } catch {
            let detail = ServerFeature.errorDetails(error)
            guard ServerFeature.isMissingColumn(detail, column: "photo_display_seconds") else { throw error }
            var compatible = insert
            compatible.photoDisplaySeconds = nil
            try await db.from("stories").insert(compatible).execute()
        }
    }

    /// Fetches a Story for its private conversation preview. Owners retain access after expiry.
    static func story(_ id: UUID) async throws -> Story? {
        do {
            let rows: [Story] = try await db.from("stories")
                .select(storySelect(includePhotoDisplaySeconds: true))
                .eq("id", value: id.uuidString).limit(1).execute().value
            return rows.first
        } catch {
            let detail = ServerFeature.errorDetails(error)
            guard ServerFeature.isMissingColumn(detail, column: "photo_display_seconds") else { throw error }
            let rows: [Story] = try await db.from("stories")
                .select(storySelect(includePhotoDisplaySeconds: false))
                .eq("id", value: id.uuidString).limit(1).execute().value
            return rows.first
        }
    }

    static func storyComments(_ story: UUID) async throws -> [StoryComment] {
        try await db.from("story_comments")
            .select("id,story_id,user_id,body,created_at,media_path,media_bucket,media_duration,author:profiles!story_comments_user_id_fkey(\(profileSelect))")
            .eq("story_id", value: story.uuidString)
            .order("created_at", ascending: true).limit(200).execute().value
    }

    static func addStoryComment(_ story: UUID, body: String) async throws {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 1000 else { throw NovaError("Le commentaire doit contenir entre 1 et 1 000 caractères.") }
        try await db.from("story_comments").insert(StoryCommentInsert(storyId: story, userId: try me(), body: text)).execute()
    }

    static func addVoiceStoryComment(_ story: UUID, file: URL, duration: Double) async throws {
        let uid = try me()
        guard duration >= 0.5, duration <= 60 else { throw NovaError("Durée de commentaire vocal invalide.") }
        let data = try Data(contentsOf: file)
        guard !data.isEmpty, data.count <= 20 * 1024 * 1024 else { throw NovaError("Le commentaire vocal dépasse la taille autorisée.") }
        let uploaded = try await MediaService.upload(data: data, ext: "m4a", contentType: "audio/mp4",
                                                     isPrivate: true, subfolder: "comment-audio")
        do {
            try await db.from("story_comments").insert(StoryCommentInsert(storyId: story, userId: uid,
                body: "🎤 Commentaire vocal", mediaPath: uploaded.path,
                mediaBucket: uploaded.bucket, mediaDuration: duration)).execute()
        } catch {
            await MediaService.remove(MediaRef(bucket: uploaded.bucket, path: uploaded.path, publicURL: nil))
            throw error
        }
    }

    static func deleteStoryComment(_ id: UUID) async throws {
        let uid = try me()
        let rows: [StoryComment] = try await db.from("story_comments")
            .select("id,story_id,user_id,body,created_at,media_path,media_bucket,media_duration")
            .eq("id", value: id.uuidString).eq("user_id", value: uid.uuidString).limit(1).execute().value
        guard let comment = rows.first else { throw NovaError("Commentaire introuvable ou suppression non autorisée.") }
        if let audio = comment.audio { try await MediaService.removeRequired(audio) }
        do {
            try await db.from("story_comments").delete().eq("id", value: id.uuidString).eq("user_id", value: uid.uuidString).execute()
        } catch {
            // Idempotent retry covers a lost response after commit; owner/RLS filters remain applied.
            try await Task.sleep(for: .milliseconds(350))
            try await db.from("story_comments").delete().eq("id", value: id.uuidString).eq("user_id", value: uid.uuidString).execute()
        }
    }

    /// Historical table-only replies, filtered to one direct conversation's two participants.
    /// Paginated so old replies remain reachable rather than stopping at a single REST page.
    static func storyReplies(storyOwner: UUID, replier: UUID) async throws -> [StoryReply] {
        do {
            return try await storyRepliesUsingOwnerColumn(storyOwner: storyOwner, replier: replier)
        } catch {
            let detail = ServerFeature.errorDetails(error)
            guard ServerFeature.isMissingColumn(detail, column: "story_owner_id") else { throw error }
            // Older migration-46 rows can still be isolated to this conversation through their
            // story FK; do not fetch a user's replies to unrelated conversations.
            return try await storyRepliesUsingStoryJoin(storyOwner: storyOwner, replier: replier)
        }
    }

    private static func storyRepliesUsingOwnerColumn(storyOwner: UUID, replier: UUID) async throws -> [StoryReply] {
        var rows: [StoryReply] = []
        var offset = 0
        let pageSize = 200
        while true {
            let page: [StoryReply] = try await db.from("story_replies")
                .select("id,story_id,user_id,body,created_at,story_owner_id")
                .eq("story_owner_id", value: storyOwner.uuidString)
                .eq("user_id", value: replier.uuidString)
                .order("created_at", ascending: true).order("id", ascending: true)
                .range(from: offset, to: offset + pageSize - 1).execute().value
            rows.append(contentsOf: page)
            if page.count < pageSize { break }
            offset += page.count
        }
        return rows
    }

    private static func storyRepliesUsingStoryJoin(storyOwner: UUID, replier: UUID) async throws -> [StoryReply] {
        var rows: [StoryReply] = []
        var offset = 0
        let pageSize = 200
        while true {
            let page: [StoryReplyWithStoryOwner] = try await db.from("story_replies")
                .select("id,story_id,user_id,body,created_at,story:stories!story_replies_story_id_fkey!inner(user_id)")
                .eq("story.user_id", value: storyOwner.uuidString)
                .eq("user_id", value: replier.uuidString)
                .order("created_at", ascending: true).order("id", ascending: true)
                .range(from: offset, to: offset + pageSize - 1).execute().value
            rows.append(contentsOf: page.compactMap(\.reply))
            if page.count < pageSize { break }
            offset += page.count
        }
        return rows
    }

    static func fetchStoryReplyDraft(story: UUID) async throws -> StoryReplyDraftServerRow? {
        let uid = try me()
        let rows: [StoryReplyDraftServerRow] = try await db.from("story_reply_drafts")
            .select("body,audio_path,audio_duration")
            .eq("user_id", value: uid.uuidString).eq("story_id", value: story.uuidString)
            .limit(1).execute().value
        return rows.first
    }

    static func saveStoryReplyDraft(story: UUID, body: String) async throws {
        guard body.count <= StoryReplyDraft.maxLength else { throw NovaError("Brouillon de réponse trop long pour la synchronisation.") }
        let uid = try me()
        let previous = try await fetchStoryReplyDraft(story: story)
        let row = StoryReplyDraftServerUpsert(userId: uid, storyId: story, body: body,
                                              audioPath: nil, audioDuration: nil, updatedAt: Date())
        try await db.from("story_reply_drafts").upsert(row, onConflict: "user_id,story_id").execute()
        if let path = previous?.audioPath { await removeStoryReplyDraftAudio(path: path) }
    }

    /// Uploads audio under an owner-only private-media folder; no conversation member can read it.
    static func saveStoryReplyAudioDraft(story: UUID, file: URL, duration: Double) async throws -> String {
        let uid = try me()
        guard duration >= 0.5, duration <= 60 else { throw NovaError("Durée de brouillon vocal invalide.") }
        let data = try Data(contentsOf: file)
        guard !data.isEmpty, data.count <= 20 * 1024 * 1024 else { throw NovaError("Le brouillon vocal dépasse la taille autorisée.") }
        let previous = try await fetchStoryReplyDraft(story: story)
        let uploaded = try await MediaService.upload(data: data, ext: "m4a", contentType: "audio/mp4",
                                                     isPrivate: true, subfolder: "story-drafts")
        let row = StoryReplyDraftServerUpsert(userId: uid, storyId: story, body: "",
                                              audioPath: uploaded.path, audioDuration: duration, updatedAt: Date())
        do {
            try await db.from("story_reply_drafts").upsert(row, onConflict: "user_id,story_id").execute()
        } catch {
            await MediaService.remove(MediaRef(bucket: uploaded.bucket, path: uploaded.path, publicURL: nil))
            throw error
        }
        if let old = previous?.audioPath, old != uploaded.path { await removeStoryReplyDraftAudio(path: old) }
        return uploaded.path
    }

    static func downloadStoryReplyDraftAudio(path: String) async throws -> Data {
        let uid = try me()
        guard StoryReplyDraftStoragePath.isOwnerPath(path, userId: uid) else {
            throw NovaError("Chemin de brouillon vocal non autorisé.")
        }
        return try await Supa.client.storage.from(Supa.privateBucket).download(path: path)
    }

    static func removeStoryReplyDraftAudio(path: String) async {
        guard let uid = try? me(), StoryReplyDraftStoragePath.isOwnerPath(path, userId: uid) else { return }
        await MediaService.remove(MediaRef(bucket: Supa.privateBucket, path: path, publicURL: nil))
    }

    static func deleteStoryReplyDraft(story: UUID) async throws {
        let uid = try me()
        let previous = try await fetchStoryReplyDraft(story: story)
        try await db.from("story_reply_drafts").delete()
            .eq("user_id", value: uid.uuidString).eq("story_id", value: story.uuidString).execute()
        if let path = previous?.audioPath { await removeStoryReplyDraftAudio(path: path) }
    }

    static func deleteStory(_ id: UUID) async throws {
        try await db.from("stories").delete().eq("id", value: id.uuidString).execute()
    }

    /// Réaction à une story — plusieurs réactions par personne et par story.
    ///
    /// Chaque envoi est conservé : la réaction part en message privé vers l'auteur (historique
    /// complet côté destinataire, notification immédiate), et la dernière réaction est mémorisée
    /// sur la story quand la table `story_reactions` l'accepte. Aucune limite d'une seule
    /// réaction par utilisateur : un même emoji peut être renvoyé plusieurs fois.
    @discardableResult
    static func react(story: UUID, author: UUID?, emoji: String) async throws -> StoryReplyTransport {
        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw NovaError("Réaction vide.") }
        let uid = try me()
        // Best-effort : garde la « dernière réaction » sur la story. Un doublon éventuel
        // n'empêche jamais l'envoi (l'historique est porté par le message ci-dessous).
        _ = try? await db.from("story_reactions")
            .insert(StoryReactionUpsert(storyId: story, userId: uid, emoji: trimmed))
            .execute()
        guard let author, author != uid else { return .storyReplies }
        let conversation = try await directConversation(with: author)
        try await send(conversation, body: trimmed)
        await pushConversation(conversation)
        return .directMessage(conversation)
    }

    /// Suggestions « Pour vous » : profils récents, par pages, hors comptes déjà connus
    /// (soi-même, abonnements, profils bloqués). Plusieurs appels successifs donnent des
    /// profils différents, ce qui permet un bouton « Voir plus » et un renouvellement.
    static func suggestions(offset: Int, limit: Int, excluding: [UUID]) async throws -> [Profile] {
        let excluded = Set(excluding)
        var collected: [Profile] = []
        var cursor = max(0, offset)
        var passes = 0
        while collected.count < limit && passes < 5 {
            passes += 1
            let rows: [Profile] = try await db.from("profiles").select(profileSelect)
                .order("created_at", ascending: false)
                .range(from: cursor, to: cursor + limit - 1)
                .execute().value
            if rows.isEmpty { break }
            cursor += rows.count
            collected += rows.filter { !excluded.contains($0.id) }
            if rows.count < limit { break }
        }
        return Array(collected.prefix(limit))
    }

    // MARK: Profiles & follows

    static func profile(_ id: UUID) async throws -> Profile? {
        let rows: [Profile] = try await db.from("profiles").select().eq("id", value: id.uuidString).limit(1).execute().value
        return rows.first
    }

    static func profile(username: String) async throws -> Profile? {
        let rows: [Profile] = try await db.from("profiles").select().eq("username", value: username.lowercased()).limit(1).execute().value
        return rows.first
    }

    static func searchProfiles(_ text: String) async throws -> [Profile] {
        let s = sanitize(text)
        guard !s.isEmpty else { return [] }
        return try await db.from("profiles").select()
            .or("username.ilike.%\(s)%,display_name.ilike.%\(s)%,first_name.ilike.%\(s)%,last_name.ilike.%\(s)%,city.ilike.%\(s)%,country.ilike.%\(s)%")
            .limit(30).execute().value
    }

    // MARK: Passport (countries, languages, local time)

    nonisolated struct CountryRow: Decodable, Sendable { let country: String? }

    /// Number of members per country code, most represented first.
    static func countryCounts() async throws -> [CountryCount] {
        let rows: [CountryRow] = try await db.from("profiles").select("country")
            .not("country", operator: .is, value: "null").limit(1000).execute().value
        var counts: [String: Int] = [:]
        for r in rows { if let c = r.country, !c.isEmpty { counts[c, default: 0] += 1 } }
        return counts.map { CountryCount(code: $0.key, count: $0.value) }
            .sorted { $0.count == $1.count ? $0.code < $1.code : $0.count > $1.count }
    }

    static func profiles(country: String, excluding: UUID?) async throws -> [Profile] {
        var q = db.from("profiles").select().eq("country", value: country)
        if let excluding { q = q.neq("id", value: excluding.uuidString) }
        return try await q.order("created_at", ascending: false).limit(50).execute().value
    }

    static func profiles(ids: [UUID]) async throws -> [Profile] {
        guard !ids.isEmpty else { return [] }
        return try await db.from("profiles").select().in("id", values: ids.map(\.uuidString)).limit(100).execute().value
    }

    /// Members who learn a language I speak, or speak a language I learn.
    static func languagePartners(spoken: [String], learning: [String], excluding: UUID?) async throws -> [Profile] {
        var found: [Profile] = []
        if !spoken.isEmpty {
            var q = db.from("profiles").select().overlaps("learning_languages", value: spoken)
            if let excluding { q = q.neq("id", value: excluding.uuidString) }
            let rows: [Profile] = try await q.limit(30).execute().value
            found = rows
        }
        if !learning.isEmpty {
            var q = db.from("profiles").select().overlaps("spoken_languages", value: learning)
            if let excluding { q = q.neq("id", value: excluding.uuidString) }
            let more: [Profile] = try await q.limit(30).execute().value
            for p in more where !found.contains(where: { $0.id == p.id }) { found.append(p) }
        }
        return found
    }

    static func recentProfiles(excluding: UUID?) async throws -> [Profile] {
        var q = db.from("profiles").select()
        if let excluding { q = q.neq("id", value: excluding.uuidString) }
        return try await q.order("created_at", ascending: false).limit(20).execute().value
    }

    static func updateProfile(_ id: UUID, _ update: ProfileUpdate) async throws {
        try await db.from("profiles").update(update).eq("id", value: id.uuidString).execute()
    }

    static func followingIds() async throws -> [UUID] {
        let rows: [FollowingIdRow] = try await db.from("follows").select("following_id")
            .eq("follower_id", value: try me().uuidString).execute().value
        return rows.map(\.followingId)
    }

    static func isFollowing(_ other: UUID) async throws -> Bool {
        let count = try await db.from("follows").select("follower_id", head: true, count: .exact)
            .eq("follower_id", value: try me().uuidString).eq("following_id", value: other.uuidString).execute().count
        return (count ?? 0) > 0
    }

    static func setFollow(_ other: UUID, on: Bool) async throws {
        let uid = try me()
        if on {
            try await db.from("follows").insert(FollowRow(followerId: uid, followingId: other)).execute()
        } else {
            try await db.from("follows").delete().eq("follower_id", value: uid.uuidString).eq("following_id", value: other.uuidString).execute()
        }
    }

    /// Demandes reçues (« Amis ») : personnes qui me suivent sans que je les suive
    /// en retour, les plus récentes d'abord (première page de `followerIds(of:)`,
    /// même borne que les listes paginées existantes).
    static func pendingFollowBackIds() async throws -> [UUID] {
        let uid = try me()
        let followers = try await followerIds(of: uid, offset: 0, limit: 100)
        guard !followers.isEmpty else { return [] }
        let following = Set(try await followingIds())
        let blockedIDs = Set(((try? await blocked()) ?? []).map(\.blockedId))
        return followers.filter { $0 != uid && !following.contains($0) && !blockedIDs.contains($0) }
    }

    /// Refuse une demande reçue : supprime le lien `other -> moi`, de la même façon
    /// que le blocage retire un abonné — sans bloquer la personne.
    static func declineFollower(_ other: UUID) async throws {
        try await db.from("follows").delete()
            .eq("follower_id", value: other.uuidString)
            .eq("following_id", value: try me().uuidString).execute()
    }
    struct Stats: Sendable { var posts = 0; var followers = 0; var following = 0 }

    static func stats(_ user: UUID) async throws -> Stats {
        async let p = db.from("posts").select("id", head: true, count: .exact).eq("user_id", value: user.uuidString).execute().count
        async let f1 = db.from("follows").select("follower_id", head: true, count: .exact).eq("following_id", value: user.uuidString).execute().count
        async let f2 = db.from("follows").select("follower_id", head: true, count: .exact).eq("follower_id", value: user.uuidString).execute().count
        return try await Stats(posts: p ?? 0, followers: f1 ?? 0, following: f2 ?? 0)
    }

    // MARK: Listes d'abonnés / d'abonnements (paginées, sans jointure fragile)

    nonisolated struct FollowEdgeRow: Decodable, Sendable {
        let followerId: UUID?
        let followingId: UUID?
        enum CodingKeys: String, CodingKey {
            case followerId = "follower_id"
            case followingId = "following_id"
        }
    }

    /// Une page d'abonnés de `user` (les personnes qui le suivent), les plus récentes d'abord.
    /// On lit d'abord les liens, puis les profils : aucune dépendance à un nom de contrainte
    /// de clé étrangère, donc rien à casser si le schéma évolue.
    static func followerIds(of user: UUID, offset: Int, limit: Int) async throws -> [UUID] {
        let rows: [FollowEdgeRow] = try await db.from("follows")
            .select("follower_id,following_id")
            .eq("following_id", value: user.uuidString)
            .order("created_at", ascending: false)
            .range(from: offset, to: offset + max(0, limit - 1))
            .execute().value
        return rows.compactMap(\.followerId)
    }

    /// Une page d'abonnements de `user` (les personnes qu'il suit), les plus récents d'abord.
    static func followingIds(of user: UUID, offset: Int, limit: Int) async throws -> [UUID] {
        let rows: [FollowEdgeRow] = try await db.from("follows")
            .select("follower_id,following_id")
            .eq("follower_id", value: user.uuidString)
            .order("created_at", ascending: false)
            .range(from: offset, to: offset + max(0, limit - 1))
            .execute().value
        return rows.compactMap(\.followingId)
    }

    /// Profils correspondant à une liste d'identifiants, dans l'ordre demandé
    /// (utilisé par les listes d'abonnés / d'abonnements paginées).
    static func profilesInOrder(ids: [UUID]) async throws -> [Profile] {
        guard !ids.isEmpty else { return [] }
        let rows: [Profile] = try await db.from("profiles").select(profileSelect)
            .in("id", values: ids.map(\.uuidString))
            .execute().value
        let rank = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return rows.sorted { (rank[$0.id] ?? .max) < (rank[$1.id] ?? .max) }
    }

    // MARK: Safety

    static func block(_ other: UUID) async throws {
        let uid = try me()
        try await db.from("blocks").insert(BlockRow(blockerId: uid, blockedId: other)).execute()
        // Blocking ends the relationship both ways (the database lets you remove someone who follows you).
        _ = try? await db.from("follows").delete().eq("follower_id", value: uid.uuidString).eq("following_id", value: other.uuidString).execute()
        _ = try? await db.from("follows").delete().eq("follower_id", value: other.uuidString).eq("following_id", value: uid.uuidString).execute()
    }

    static func unblock(_ other: UUID) async throws {
        try await db.from("blocks").delete().eq("blocker_id", value: try me().uuidString).eq("blocked_id", value: other.uuidString).execute()
    }

    static func blocked() async throws -> [BlockedEntry] {
        try await db.from("blocks").select("blocked_id, blocked:profiles!blocks_blocked_id_fkey(*)")
            .eq("blocker_id", value: try me().uuidString).execute().value
    }

    static func report(user: UUID?, post: UUID?, reason: String) async throws {
        try await db.from("reports").insert(ReportInsert(reporterId: try me(), targetUserId: user, targetPostId: post, reason: reason)).execute()
    }

    // MARK: Messaging

    static func conversations() async throws -> [Conversation] {
        try await db.from("conversations").select("*, conversation_members(user_id, last_read_at, profiles(*))")
            .order("last_message_at", ascending: false).limit(100).execute().value
    }

    static func directConversation(with other: UUID) async throws -> UUID {
        try await db.rpc("get_or_create_direct_conversation", params: OtherUserParams(other: other)).execute().value
    }

    static func messages(_ conv: UUID, after: Date? = nil) async throws -> [Message] {
        var q = db.from("messages").select().eq("conversation_id", value: conv.uuidString)
        if let after { q = q.gt("created_at", value: iso(after)) }
        let rows: [Message] = try await q.order("created_at", ascending: false).limit(200).execute().value
        return rows.reversed()
    }

    /// One page of history walking backwards: the `limit` messages just before `before`
    /// (or the latest ones when `before` is nil), returned oldest-first.
    static func messagesPage(_ conv: UUID, before: Date? = nil, limit: Int = 50) async throws -> [Message] {
        var q = db.from("messages").select().eq("conversation_id", value: conv.uuidString)
        if let before { q = q.lt("created_at", value: iso(before)) }
        let rows: [Message] = try await q.order("created_at", ascending: false).limit(limit).execute().value
        return rows.reversed()
    }

    static func message(_ id: UUID) async throws -> Message? {
        let rows: [Message] = try await db.from("messages").select().eq("id", value: id.uuidString).limit(1).execute().value
        return rows.first
    }

    static func conversation(_ id: UUID) async throws -> Conversation? {
        let rows: [Conversation] = try await db.from("conversations")
            .select("*, conversation_members(user_id, last_read_at, profiles(*))")
            .eq("id", value: id.uuidString).limit(1).execute().value
        return rows.first
    }

    /// Group creation goes through the SECURITY DEFINER RPC (migration 28):
    /// it checks the caller, drops blocked/existing/self ids and inserts membership rows.
    static func createGroupConversation(title: String, members: [UUID]) async throws -> UUID {
        try await db.rpc("create_group_conversation", params: GroupConversationParams(title: title, memberIds: members)).execute().value
    }

    static func setProfileMusic(_ music: ProfileMusic?) async throws {
        try await db.from("profiles").update(ProfileMusicUpdate(profileMusic: music))
            .eq("id", value: try me().uuidString).execute()
    }

    static func send(_ conv: UUID, body: String, mediaPath: String? = nil, mediaBucket: String? = nil, mediaKind: String? = nil, thumbPath: String? = nil, duration: Double? = nil, storyId: UUID? = nil) async throws {
        try await db.from("messages").insert(MessageInsert(conversationId: conv, senderId: try me(), body: body, mediaPath: mediaPath, mediaBucket: mediaBucket, mediaKind: mediaKind, mediaThumbPath: thumbPath, mediaDuration: duration, storyId: storyId)).execute()
    }

    /// Retracts any own DM message. Private media and a video thumbnail must both be in the
    /// sender's exact conversation folder; Storage is confirmed before the row is cleared.
    /// The idempotent RPC is retried once for a lost response after server commit.
    static func retractMessage(_ message: Message) async throws {
        let uid = try me()
        guard message.senderId == uid else { throw NovaError("Vous ne pouvez retirer que vos propres messages.") }
        if message.retractedAt != nil { return }

        var paths: [String] = []
        for path in [message.mediaPath, message.mediaThumbPath].compactMap({ $0 }) {
            guard message.mediaBucket == Supa.privateBucket,
                  StoryReplyDraftStoragePath.isOwnedDMPath(path, userId: uid, conversationId: message.conversationId) else {
                throw NovaError("Chemin de média privé invalide; le message n'a pas été modifié.")
            }
            if !paths.contains(path) { paths.append(path) }
        }
        for path in paths {
            try await MediaService.removeRequired(MediaRef(bucket: Supa.privateBucket, path: path, publicURL: nil))
        }

        struct P: Encodable { let p_message: UUID }
        do {
            try await db.rpc("retract_message", params: P(p_message: message.id)).execute()
        } catch {
            // The function returns successfully when the first request committed but its response
            // was lost. Retrying this owner-checked RPC is safe and avoids a dangling message row.
            try await Task.sleep(for: .milliseconds(350))
            try await db.rpc("retract_message", params: P(p_message: message.id)).execute()
        }
    }

    /// Compatibility guard for the Story-specific action; it delegates to the general DM path.
    static func retractStoryVoiceReply(_ message: Message) async throws {
        guard message.storyId != nil, message.isAudio else {
            throw NovaError("Cette réponse vocale ne peut pas être supprimée depuis ce compte.")
        }
        try await retractMessage(message)
    }

    /// Sends a post into a conversation. The recipient only sees its content if the post's own
    /// visibility allows it (RLS) — sharing never widens the audience.
    static func sharePost(_ post: UUID, to conv: UUID, note: String) async throws {
        try await db.from("messages").insert(MessageInsert(conversationId: conv, senderId: try me(), body: note,
                                                           mediaPath: nil, mediaBucket: nil, mediaKind: nil,
                                                           sharedPostId: post)).execute()
    }

    static func markRead(_ conv: UUID) async {
        guard let uid = try? me() else { return }
        _ = try? await db.from("conversation_members").update(ReadAtUpdate(lastReadAt: Date()))
            .eq("conversation_id", value: conv.uuidString).eq("user_id", value: uid.uuidString).execute()
    }

    // MARK: Stories — réponses (migration 46)

    /// Où la réponse a réellement été enregistrée.
    nonisolated enum StoryReplyTransport: Sendable, Equatable {
        /// Table dédiée `story_replies` (migration 46 déployée).
        case storyReplies
        /// Message privé vers l'auteur, dans la conversation qui leur est propre.
        case directMessage(UUID)
    }

    /// New replies are canonical private messages (one row, never dual-written to
    /// `story_replies`). The Story foreign key gives the chat its preview and keeps replies
    /// synchronized across devices; the migration-only fallback remains an explicit caption.
    static func replyToStory(_ story: UUID, author: UUID, draft: StoryReplyDraft) async throws -> StoryReplyTransport {
        guard draft.canSend else { throw NovaError(draft.validationMessage ?? "Message invalide.") }
        let uid = try me()
        guard uid != author else { throw NovaError("Vous ne pouvez pas répondre à votre propre story.") }
        let conversation = try await directConversation(with: author)
        do {
            try await send(conversation, body: draft.normalized, storyId: story)
        } catch {
            let detail = ServerFeature.errorDetails(error)
            guard ServerFeature.isMissingColumn(detail, column: "story_id") else { throw error }
            // Until the additive link column is installed, preserve the real reply as a normal
            // private message rather than losing it or claiming that a Story card was attached.
            try await send(conversation, body: "↩︎ Réponse à une story : \(draft.normalized)")
        }
        await pushConversation(conversation)
        return .directMessage(conversation)
    }

    /// Uploads a recorded voice reply into the same direct conversation and links the Story.
    static func replyWithAudioToStory(_ story: UUID, author: UUID, file: URL, duration: Double) async throws -> UUID {
        let uid = try me()
        guard uid != author, duration >= 0.5, duration <= 60 else { throw NovaError("Message vocal invalide.") }
        let conversation = try await directConversation(with: author)
        let uploaded = try await MediaService.uploadDMFile(
            file, ext: "m4a", contentType: "audio/mp4", conversation: conversation,
            progress: { _ in }
        )
        do {
            do {
                try await send(conversation, body: "🎤 Message vocal", mediaPath: uploaded.path,
                               mediaBucket: uploaded.bucket, mediaKind: "audio", duration: duration, storyId: story)
            } catch {
                let detail = ServerFeature.errorDetails(error)
                guard ServerFeature.isMissingColumn(detail, column: "story_id") else { throw error }
                try await send(conversation, body: "🎤 Réponse vocale à une story",
                               mediaPath: uploaded.path, mediaBucket: uploaded.bucket,
                               mediaKind: "audio", duration: duration)
            }
        } catch {
            await MediaService.remove(MediaRef(bucket: uploaded.bucket, path: uploaded.path, publicURL: nil))
            throw error
        }
        await pushConversation(conversation)
        return conversation
    }

    /// Notification push aux autres membres d'une conversation (fonction `push`).
    private nonisolated struct ConversationPush: Encodable, Sendable { let conversation_id: String }

    static func pushConversation(_ conv: UUID) async {
        _ = try? await Supa.client.functions.invoke(
            "push",
            options: FunctionInvokeOptions(method: .post,
                                           body: ConversationPush(conversation_id: conv.uuidString.lowercased()))
        )
    }

    // MARK: Notifications

    static func notifications() async throws -> [AppNotification] {
        try await db.from("notifications").select("*, actor:profiles!notifications_actor_id_fkey(*)")
            .eq("user_id", value: try me().uuidString)
            .order("created_at", ascending: false).limit(100).execute().value
    }

    static func unreadNotificationCount() async throws -> Int {
        let count = try await db.from("notifications").select("id", head: true, count: .exact)
            .eq("user_id", value: try me().uuidString).eq("read", value: false).execute().count
        return count ?? 0
    }

    static func markAllNotificationsRead() async throws {
        try await db.from("notifications").update(ReadFlag(read: true))
            .eq("user_id", value: try me().uuidString).eq("read", value: false).execute()
    }

    /// Marque UNE notification lue (tap in-app ou tap push résolu par son id).
    /// Restreint au compte courant : ne touche ni le compteur des autres ni les préférences.
    static func markNotificationRead(id: UUID) async throws {
        try await db.from("notifications").update(ReadFlag(read: true))
            .eq("id", value: id.uuidString).eq("user_id", value: try me().uuidString).execute()
    }

    /// Lot 2 : acquitte d'un coup les notifications réellement affichées à l'utilisateur
    /// (une seule requête). Les notifications masquées par ses préférences ne sont pas
    /// touchées : il ne perd pas le badge d'un contenu qu'il n'a jamais vu.
    static func markNotificationsRead(ids: [UUID]) async throws {
        guard !ids.isEmpty else { return }
        try await db.from("notifications").update(ReadFlag(read: true))
            .in("id", values: ids.map(\.uuidString))
            .eq("user_id", value: try me().uuidString).execute()
    }

    /// Tap push sans `notification_id` (payload ancien ou lookup serveur sans résultat) :
    /// marque lues les non-lues du compte courant correspondant au type + contenu visés.
    static func markNotificationsRead(kind: String, postId: UUID? = nil, conversationId: UUID? = nil,
                                      channelId: UUID? = nil, matchId: UUID? = nil, roomId: UUID? = nil,
                                      liveId: UUID? = nil, founderInvitationId: UUID? = nil) async throws {
        let uid = try me().uuidString
        var q = try db.from("notifications").update(ReadFlag(read: true))
            .eq("user_id", value: uid).eq("read", value: false).eq("kind", value: kind)
        if let postId { q = q.eq("post_id", value: postId.uuidString) }
        if let conversationId { q = q.eq("conversation_id", value: conversationId.uuidString) }
        if let channelId { q = q.eq("channel_id", value: channelId.uuidString) }
        if let matchId { q = q.eq("match_id", value: matchId.uuidString) }
        if let roomId { q = q.eq("room_id", value: roomId.uuidString) }
        if let liveId { q = q.eq("live_id", value: liveId.uuidString) }
        if let founderInvitationId { q = q.eq("founder_invitation_id", value: founderInvitationId.uuidString) }
        try await q.execute()
    }

    // MARK: Private settings

    static func privateProfile() async throws -> PrivateProfile? {
        let rows: [PrivateProfile] = try await db.from("private_profiles").select().eq("id", value: try me().uuidString).limit(1).execute().value
        return rows.first
    }

    static func updateNotificationPrefs(_ prefs: NotificationPrefsUpdate) async throws {
        try await db.from("private_profiles").update(prefs).eq("id", value: try me().uuidString).execute()
    }

    /// Saisie unique de la date de naissance (le serveur la verrouille ensuite, migration 42).
    /// Le SELECT de retour évite de signaler un succès si RLS n'a modifié aucune ligne.
    static func setBirthDateOnce(_ date: String) async throws {
        let userId = try me()
        let rows: [IdRow] = try await db.from("private_profiles")
            .update(BirthDateUpdate(birthDate: date))
            .eq("id", value: userId.uuidString)
            .select("id")
            .execute().value
        guard rows.contains(where: { $0.id == userId }) else {
            throw NovaError("La date de naissance n'a pas été enregistrée. Réessayez.")
        }
    }

    /// Demande de correction d'une date déjà verrouillée, examinée par l'OWNER.
    static func requestBirthDateCorrection(_ date: String, reason: String) async throws {
        try await db.from("birth_date_corrections")
            .insert(BirthDateCorrectionInsert(userId: try me(), requestedDate: date, reason: reason)).execute()
    }

    static func updateHidePresence(_ hide: Bool) async throws {
        try await db.from("private_profiles").update(HidePresenceUpdate(hidePresence: hide)).eq("id", value: try me().uuidString).execute()
    }

    // MARK: Presence (no history: one row per person, only "online now" is ever returned)

    static func presencePing(online: Bool) async {
        _ = try? await db.rpc("presence_ping", params: PresencePingParams(online: online)).execute()
    }

    static func onlineAmong(_ ids: [UUID]) async throws -> Set<UUID> {
        guard !ids.isEmpty else { return [] }
        let rows: [LooseUUID] = try await db.rpc("online_among", params: OnlineAmongParams(ids: Array(ids.prefix(200)))).execute().value
        return Set(rows.compactMap(\.value))
    }

    // MARK: Personal sounds (private to their owner)

    static func mySounds() async throws -> [UserSound] {
        try await db.from("user_sounds").select().eq("user_id", value: try me().uuidString)
            .order("created_at", ascending: false).limit(100).execute().value
    }

    static func addSound(_ insert: UserSoundInsert) async throws {
        try await db.from("user_sounds").insert(insert).execute()
    }

    static func deleteSound(_ s: UserSound) async throws {
        try await db.from("user_sounds").delete().eq("id", value: s.id.uuidString).execute()
        _ = try? await db.storage.from("private-media").remove(paths: [s.path])
    }

    /// Strips characters that would break PostgREST filter syntax.
    static func sanitize(_ s: String) -> String {
        let banned = CharacterSet(charactersIn: ",()%*\\:\"'")
        return s.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: banned).joined()
    }
}
