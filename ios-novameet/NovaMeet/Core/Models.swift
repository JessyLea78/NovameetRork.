import Foundation

nonisolated struct Profile: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var username: String
    var firstName: String?
    var lastName: String?
    var displayName: String?
    var bio: String?
    var avatarUrl: String?
    var bannerUrl: String?
    var country: String?
    var city: String?
    var language: String?
    var timezone: String?
    var spokenLanguages: [String]?
    var learningLanguages: [String]?
    /// Music chosen by the owner, shown on the profile (jsonb: title/url/artist/duration).
    var profileMusic: ProfileMusic? = nil
    var showLocation: Bool
    var isPrivate: Bool
    var isVerified: Bool
    var invisible: Bool? = nil
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, username, bio, country, city, language, timezone
        case spokenLanguages = "spoken_languages"
        case learningLanguages = "learning_languages"
        case firstName = "first_name"
        case lastName = "last_name"
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
        case bannerUrl = "banner_url"
        case profileMusic = "profile_music"
        case showLocation = "show_location"
        case isPrivate = "is_private"
        case isVerified = "is_verified"
        case invisible
        case createdAt = "created_at"
    }

    var name: String {
        if let d = displayName, !d.trimmingCharacters(in: .whitespaces).isEmpty { return d }
        return username
    }
    var avatarURL: URL? { avatarUrl.flatMap(URL.init(string:)) }
    var bannerURL: URL? { bannerUrl.flatMap(URL.init(string:)) }
    var locationText: String? {
        guard showLocation else { return nil }
        let countryName = country.flatMap { Locale(identifier: "fr_FR").localizedString(forRegionCode: $0) }
        let parts = [city, countryName].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

nonisolated struct ResolvedMention: Hashable, Sendable {
    let username: String
    let profileId: UUID
}

/// Resolves only exact, explicitly selected @username tokens. This is deliberately the same
/// boundary rule as the server trigger; similar prefixes and hand-typed unknown handles do not tag.
nonisolated enum MentionSelection {
    static func resolve(_ text: String, selectedProfiles: [String: UUID]) -> [ResolvedMention] {
        guard !text.isEmpty, !selectedProfiles.isEmpty,
              let regex = try? NSRegularExpression(pattern: "(?:^|[^A-Za-z0-9_.])@([A-Za-z0-9_.]{2,30})(?=$|[^A-Za-z0-9_.])") else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var seen = Set<UUID>()
        return matches.compactMap { match in
            guard match.numberOfRanges > 1 else { return nil }
            let username = ns.substring(with: match.range(at: 1))
            guard let profileId = selectedProfiles[username.lowercased()], seen.insert(profileId).inserted else { return nil }
            return ResolvedMention(username: username.lowercased(), profileId: profileId)
        }
    }
}

nonisolated struct PostPhotoTag: Codable, Hashable, Sendable, Identifiable {
    let profileId: UUID
    let x: Double
    let y: Double
    var id: UUID { profileId }
    enum CodingKeys: String, CodingKey {
        case x, y
        case profileId = "profile_id"
    }
    var isNormalized: Bool { (0...1).contains(x) && (0...1).contains(y) }
}

/// Wire adapter for the existing PostgreSQL `posts.photo_tags text[]` column.
/// Each new position tag is stored as one JSON-encoded text element; unknown historical
/// elements stay opaque so reading/editing new tags never drops old values.
nonisolated struct PostPhotoTagTextArray: Codable, Hashable, Sendable {
    private enum Entry: Hashable, Sendable {
        case positioned(PostPhotoTag)
        case opaque(String)
    }
    private var entries: [Entry]

    init(tags: [PostPhotoTag] = [], preservingOpaqueValues: [String] = []) {
        entries = preservingOpaqueValues.map { Entry.opaque($0) } + tags.map { Entry.positioned($0) }
    }

    var positionedTags: [PostPhotoTag] {
        entries.compactMap { entry in
            switch entry {
            case .positioned(let tag): return tag
            case .opaque: return nil
            }
        }
    }

    var opaqueValues: [String] {
        entries.compactMap { entry in
            switch entry {
            case .opaque(let value): return value
            case .positioned: return nil
            }
        }
    }

    func replacingPositionedTags(with tags: [PostPhotoTag]) -> Self {
        var output: [Entry] = []
        var inserted = false
        for entry in entries {
            switch entry {
            case .opaque:
                output.append(entry)
            case .positioned:
                if !inserted {
                    output.append(contentsOf: tags.map { Entry.positioned($0) })
                    inserted = true
                }
            }
        }
        if !inserted { output.append(contentsOf: tags.map { Entry.positioned($0) }) }
        var copy = self
        copy.entries = output
        return copy
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let values = try container.decode([String].self)
        entries = values.map { raw in
            guard let data = raw.data(using: .utf8),
                  let tag = try? JSONDecoder().decode(PostPhotoTag.self, from: data) else {
                return .opaque(raw)
            }
            return .positioned(tag)
        }
    }

    func encode(to encoder: Encoder) throws {
        let values = try entries.map { entry -> String in
            switch entry {
            case .opaque(let raw): return raw
            case .positioned(let tag):
                let data = try JSONEncoder().encode(tag)
                guard let raw = String(data: data, encoding: .utf8) else {
                    throw EncodingError.invalidValue(tag, .init(codingPath: encoder.codingPath, debugDescription: "Could not encode photo tag as UTF-8 text"))
                }
                return raw
            }
        }
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }
}

/// Maps normalized source-image coordinates to/from the visible preview/feed frame,
/// accounting for aspect-fit letterboxing and aspect-fill cropping.
nonisolated enum PhotoTagPlacement {
    static func point(x: Double, y: Double, mediaAspect: Double, frame: CGSize, fill: Bool) -> CGPoint? {
        guard frame.width > 0, frame.height > 0, mediaAspect > 0 else { return nil }
        let frameAspect = Double(frame.width / frame.height)
        var fractionX = 1.0, fractionY = 1.0, offsetX = 0.0, offsetY = 0.0
        if fill {
            if mediaAspect > frameAspect {
                fractionX = frameAspect / mediaAspect
                offsetX = (1 - fractionX) / 2
            } else if mediaAspect < frameAspect {
                fractionY = mediaAspect / frameAspect
                offsetY = (1 - fractionY) / 2
            }
        } else {
            if mediaAspect > frameAspect {
                fractionY = frameAspect / mediaAspect
                offsetY = (1 - fractionY) / 2
            } else if mediaAspect < frameAspect {
                fractionX = mediaAspect / frameAspect
                offsetX = (1 - fractionX) / 2
            }
        }
        let px = fill ? (x - offsetX) / fractionX : offsetX + x * fractionX
        let py = fill ? (y - offsetY) / fractionY : offsetY + y * fractionY
        guard (0...1).contains(px), (0...1).contains(py) else { return nil }
        return CGPoint(x: frame.width * px, y: frame.height * py)
    }

    static func coordinates(at point: CGPoint, mediaAspect: Double, frame: CGSize, fill: Bool) -> (x: Double, y: Double)? {
        guard frame.width > 0, frame.height > 0, mediaAspect > 0 else { return nil }
        let px = Double(point.x / frame.width), py = Double(point.y / frame.height)
        guard (0...1).contains(px), (0...1).contains(py) else { return nil }
        let frameAspect = Double(frame.width / frame.height)
        var fractionX = 1.0, fractionY = 1.0, offsetX = 0.0, offsetY = 0.0
        if fill {
            if mediaAspect > frameAspect {
                fractionX = frameAspect / mediaAspect
                offsetX = (1 - fractionX) / 2
            } else if mediaAspect < frameAspect {
                fractionY = mediaAspect / frameAspect
                offsetY = (1 - fractionY) / 2
            }
        } else {
            if mediaAspect > frameAspect {
                fractionY = frameAspect / mediaAspect
                offsetY = (1 - fractionY) / 2
            } else if mediaAspect < frameAspect {
                fractionX = mediaAspect / frameAspect
                offsetX = (1 - fractionX) / 2
            }
        }
        let x = fill ? offsetX + px * fractionX : (px - offsetX) / fractionX
        let y = fill ? offsetY + py * fractionY : (py - offsetY) / fractionY
        guard (0...1).contains(x), (0...1).contains(y) else { return nil }
        return (x, y)
    }
}

nonisolated struct Post: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let userId: UUID
    let kind: String
    var caption: String
    var mediaUrl: String?
    var mediaPath: String?
    var mediaBucket: String?
    var hashtags: [String]
    var visibility: String
    var allowDownload: Bool
    var likeCount: Int
    var commentCount: Int
    var viewCount: Int
    let createdAt: Date
    var author: Profile?
    /// Also listed on the author's profile grid (the home feed always shows it to its audience).
    var showOnProfile: Bool? = nil
    /// "original" (natural ratio), "fit" (4:5 frame with bands) or "fill" (4:5 filled).
    var mediaFit: String? = nil
    /// width / height of the media, used to keep its natural ratio in the feed.
    var mediaAspect: Double? = nil
    /// Publication épinglée en tête du profil (date d'épinglage) et qui peut commenter.
    var pinnedAt: Date? = nil
    var commentsPolicy: String? = nil
    var photoTags: PostPhotoTagTextArray? = nil
    var taggedProfileIds: [UUID]? = nil
    /// Carousel items loaded separately (one grouped query via PostEngagement), not a posts column.
    var mediaList: [PostMedia]? = nil

    enum CodingKeys: String, CodingKey {
        case id, kind, caption, hashtags, visibility, author
        case pinnedAt = "pinned_at"
        case commentsPolicy = "comments_policy"
        case photoTags = "photo_tags"
        case taggedProfileIds = "tagged_profile_ids"
        case userId = "user_id"
        case mediaUrl = "media_url"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
        case allowDownload = "allow_download"
        case likeCount = "like_count"
        case commentCount = "comment_count"
        case viewCount = "view_count"
        case createdAt = "created_at"
        case showOnProfile = "show_on_profile"
        case mediaFit = "media_fit"
        case mediaAspect = "media_aspect"
    }

    var isOnProfile: Bool { showOnProfile ?? true }
    var isPrivate: Bool { visibility == "private" }
    /// Ratio used by the feed card: natural ratio (bounded) or 4:5 for fit / fill.
    var displayAspect: CGFloat {
        switch mediaFit {
        case "fit", "fill": return 4.0 / 5.0
        default:
            guard let a = mediaAspect, a > 0 else { return 4.0 / 5.0 }
            return CGFloat(min(max(a, 0.56), 1.91))
        }
    }
    var fillsFrame: Bool { mediaFit == "fill" }

    var media: MediaRef? {
        MediaRef.legacy(bucket: mediaBucket, path: mediaPath, url: mediaUrl)
    }
    var isVideo: Bool { kind == "video" }
}

nonisolated struct PostInsert: Encodable, Sendable {
    let userId: UUID
    let kind: String
    let caption: String
    let mediaUrl: String?
    let mediaPath: String?
    let mediaBucket: String
    let hashtags: [String]
    let taggedUsernames: [String]
    var taggedProfileIds: [UUID]?
    let visibility: String
    let allowDownload: Bool
    var showOnProfile: Bool = true
    var mediaFit: String = "original"
    var mediaAspect: Double? = nil
    var photoTags: PostPhotoTagTextArray = PostPhotoTagTextArray()

    enum CodingKeys: String, CodingKey {
        case kind, caption, hashtags, visibility
        case userId = "user_id"
        case mediaUrl = "media_url"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
        case taggedUsernames = "tagged_usernames"
        case taggedProfileIds = "tagged_profile_ids"
        case allowDownload = "allow_download"
        case showOnProfile = "show_on_profile"
        case mediaFit = "media_fit"
        case mediaAspect = "media_aspect"
        case photoTags = "photo_tags"
    }
}

nonisolated struct PostPhotoTagsUpdate: Encodable, Sendable {
    var taggedProfileIds: [UUID]?
    let photoTags: PostPhotoTagTextArray
    enum CodingKeys: String, CodingKey {
        case taggedProfileIds = "tagged_profile_ids"
        case photoTags = "photo_tags"
    }
}

nonisolated struct PostMedia: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let postId: UUID
    let position: Int
    let kind: String
    var mediaUrl: String?
    var mediaPath: String?
    var mediaBucket: String?
    enum CodingKeys: String, CodingKey {
        case id, position, kind
        case postId = "post_id"
        case mediaUrl = "media_url"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
    }
    var media: MediaRef {
        MediaRef.legacy(bucket: mediaBucket, path: mediaPath, url: mediaUrl)
            ?? MediaRef(bucket: mediaBucket ?? "media", path: mediaPath, publicURL: mediaUrl)
    }
    var isVideo: Bool { kind == "video" }
}

nonisolated struct PostMediaInsert: Encodable, Sendable {
    let postId: UUID
    let position: Int
    let kind: String
    let mediaUrl: String?
    let mediaPath: String?
    let mediaBucket: String
    enum CodingKeys: String, CodingKey {
        case position, kind
        case postId = "post_id"
        case mediaUrl = "media_url"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
    }
}

/// `profiles.profile_music` (jsonb). Only catalogue tracks (public URL) are stored,
/// so any visitor can play it; personal sounds stay private and are not offered here.
nonisolated struct ProfileMusic: Codable, Hashable, Sendable {
    var title: String
    var url: String
    var artist: String? = nil
    var duration: Double? = nil
    var category: String? = nil
    enum CodingKeys: String, CodingKey { case title, url, artist, duration, category }
    init(title: String, url: String, artist: String? = nil, duration: Double? = nil, category: String? = nil) {
        self.title = title; self.url = url; self.artist = artist; self.duration = duration; self.category = category
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        artist = try c.decodeIfPresent(String.self, forKey: .artist)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        category = try c.decodeIfPresent(String.self, forKey: .category)
    }
}

nonisolated struct ProfileMusicUpdate: Encodable, Sendable {
    let profileMusic: ProfileMusic?
    enum CodingKeys: String, CodingKey { case profileMusic = "profile_music" }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(profileMusic, forKey: .profileMusic) // null explicite pour retirer
    }
}

nonisolated struct GroupConversationParams: Encodable, Sendable {
    let title: String
    let memberIds: [UUID]
    enum CodingKeys: String, CodingKey {
        case title = "p_title"
        case memberIds = "p_member_ids"
    }
}

nonisolated struct Story: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let userId: UUID
    let mediaUrl: String?
    let mediaPath: String?
    let mediaBucket: String?
    let kind: String
    let createdAt: Date
    let expiresAt: Date
    var author: Profile?
    // Music (original / licensed catalogue track by URL, or one of the author's own sounds by private path).
    var musicUrl: String? = nil
    var musicPath: String? = nil
    var musicTitle: String? = nil
    var musicStart: Double? = nil
    var musicVolume: Double? = nil
    var originalVolume: Double? = nil
    /// Video playback duration. Kept separate from photo display timing.
    var durationSeconds: Double? = nil
    /// Photo-only display time; nil preserves the historical five-second photo behavior.
    var photoDisplaySeconds: Double? = nil
    var clipStart: Double? = nil

    enum CodingKeys: String, CodingKey {
        case id, kind, author
        case userId = "user_id"
        case mediaUrl = "media_url"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
        case createdAt = "created_at"
        case expiresAt = "expires_at"
        case musicUrl = "music_url"
        case musicPath = "music_path"
        case musicTitle = "music_title"
        case musicStart = "music_start"
        case musicVolume = "music_volume"
        case originalVolume = "original_volume"
        case durationSeconds = "duration_seconds"
        case photoDisplaySeconds = "photo_display_seconds"
        case clipStart = "clip_start"
    }
    var media: MediaRef {
        MediaRef.legacy(bucket: mediaBucket, path: mediaPath, url: mediaUrl)
            ?? MediaRef(bucket: mediaBucket ?? "media", path: mediaPath, publicURL: mediaUrl)
    }
    var music: MediaRef? {
        if let musicPath { return MediaRef(bucket: "private-media", path: musicPath, publicURL: nil) }
        if let musicUrl { return MediaRef(bucket: "media", path: nil, publicURL: musicUrl) }
        return nil
    }
}

/// Music settings chosen in the story editor.
nonisolated struct StoryMusicChoice: Equatable, Sendable {
    var title: String
    var url: String?
    var path: String?
    var start: Double = 0
    var volume: Double = 0.8
}

nonisolated struct StoryInsert: Encodable, Sendable {
    let userId: UUID
    let mediaPath: String
    let mediaBucket: String
    let kind: String
    let visibility: String
    var musicUrl: String? = nil
    var musicPath: String? = nil
    var musicTitle: String? = nil
    var musicStart: Double? = nil
    var musicVolume: Double? = nil
    var originalVolume: Double? = nil
    var durationSeconds: Double? = nil
    /// Photo-only display time; nil lets the viewer keep its historical default.
    var photoDisplaySeconds: Double? = nil
    enum CodingKeys: String, CodingKey {
        case kind, visibility
        case userId = "user_id"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
        case musicUrl = "music_url"
        case musicPath = "music_path"
        case musicTitle = "music_title"
        case musicStart = "music_start"
        case musicVolume = "music_volume"
        case originalVolume = "original_volume"
        case durationSeconds = "duration_seconds"
        case photoDisplaySeconds = "photo_display_seconds"
    }
}

nonisolated struct StoryReactionUpsert: Encodable, Sendable {
    let storyId: UUID
    let userId: UUID
    let emoji: String
    enum CodingKeys: String, CodingKey {
        case emoji
        case storyId = "story_id"
        case userId = "user_id"
    }
}

nonisolated struct Comment: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let postId: UUID
    let userId: UUID
    var body: String
    let createdAt: Date
    var author: Profile?
    var parentId: UUID? = nil
    var likeCount: Int? = nil
    var editedAt: Date? = nil
    var mediaPath: String? = nil
    var mediaBucket: String? = nil
    var mediaDuration: Double? = nil
    enum CodingKeys: String, CodingKey {
        case id, body, author
        case postId = "post_id"
        case userId = "user_id"
        case createdAt = "created_at"
        case parentId = "parent_id"
        case likeCount = "like_count"
        case editedAt = "edited_at"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
        case mediaDuration = "media_duration"
    }
    var audio: MediaRef? {
        guard mediaPath != nil, let mediaBucket else { return nil }
        return MediaRef(bucket: mediaBucket, path: mediaPath, publicURL: nil)
    }
}

nonisolated struct StoryComment: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let storyId: UUID
    let userId: UUID
    var body: String
    let createdAt: Date
    var author: Profile?
    var mediaPath: String? = nil
    var mediaBucket: String? = nil
    var mediaDuration: Double? = nil
    enum CodingKeys: String, CodingKey {
        case id, body, author
        case storyId = "story_id"
        case userId = "user_id"
        case createdAt = "created_at"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
        case mediaDuration = "media_duration"
    }
    var audio: MediaRef? {
        guard mediaPath != nil, let mediaBucket else { return nil }
        return MediaRef(bucket: mediaBucket, path: mediaPath, publicURL: nil)
    }
}

nonisolated struct StoryCommentInsert: Encodable, Sendable {
    let storyId: UUID
    let userId: UUID
    let body: String
    var mediaPath: String? = nil
    var mediaBucket: String? = nil
    var mediaDuration: Double? = nil
    enum CodingKeys: String, CodingKey {
        case body
        case storyId = "story_id"
        case userId = "user_id"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
        case mediaDuration = "media_duration"
    }
}

nonisolated struct CommentInsert: Encodable, Sendable {
    let postId: UUID
    let userId: UUID
    let body: String
    var parentId: UUID? = nil
    var mediaPath: String? = nil
    var mediaBucket: String? = nil
    var mediaDuration: Double? = nil
    enum CodingKeys: String, CodingKey {
        case body
        case postId = "post_id"
        case userId = "user_id"
        case parentId = "parent_id"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
        case mediaDuration = "media_duration"
    }
}

nonisolated struct CommentBodyUpdate: Encodable, Sendable { let body: String }

nonisolated struct CommentLikeRow: Codable, Sendable {
    let commentId: UUID
    let userId: UUID
    enum CodingKeys: String, CodingKey {
        case commentId = "comment_id"
        case userId = "user_id"
    }
}

nonisolated struct PinUpdate: Encodable, Sendable {
    let pinnedAt: Date?
    enum CodingKeys: String, CodingKey { case pinnedAt = "pinned_at" }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(pinnedAt, forKey: .pinnedAt) // null explicite pour désépingler
    }
}

nonisolated struct CommentsPolicyUpdate: Encodable, Sendable {
    let commentsPolicy: String
    enum CodingKeys: String, CodingKey { case commentsPolicy = "comments_policy" }
}

nonisolated struct ShowOnProfileUpdate: Encodable, Sendable {
    let showOnProfile: Bool
    enum CodingKeys: String, CodingKey { case showOnProfile = "show_on_profile" }
}

nonisolated struct CommentReportInsert: Encodable, Sendable {
    let reporterId: UUID
    let targetUserId: UUID
    let targetPostId: UUID
    let targetCommentId: UUID
    let reason: String
    enum CodingKeys: String, CodingKey {
        case reason
        case reporterId = "reporter_id"
        case targetUserId = "target_user_id"
        case targetPostId = "target_post_id"
        case targetCommentId = "target_comment_id"
    }
}

/// A private sound recorded or imported by its owner, reusable in their stories.
nonisolated struct UserSound: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let userId: UUID
    var title: String
    let path: String
    let duration: Double?
    let source: String
    let createdAt: Date
    enum CodingKeys: String, CodingKey {
        case id, title, path, duration, source
        case userId = "user_id"
        case createdAt = "created_at"
    }
}

nonisolated struct UserSoundInsert: Encodable, Sendable {
    let userId: UUID
    let title: String
    let path: String
    let duration: Double
    let source: String
    enum CodingKeys: String, CodingKey {
        case title, path, duration, source
        case userId = "user_id"
    }
}

nonisolated struct PresencePingParams: Encodable, Sendable { let online: Bool }
nonisolated struct OnlineAmongParams: Encodable, Sendable { let ids: [UUID] }

/// A uuid returned by a SETOF-uuid RPC: PostgREST may send it bare or wrapped in an object.
nonisolated struct LooseUUID: Decodable, Sendable {
    let value: UUID?
    init(from decoder: Decoder) throws {
        let single = try decoder.singleValueContainer()
        if let s = try? single.decode(String.self) { value = UUID(uuidString: s); return }
        if let dict = try? single.decode([String: String].self) { value = dict.values.first.flatMap(UUID.init(uuidString:)); return }
        value = nil
    }
}
nonisolated struct BirthDateUpdate: Encodable, Sendable {
    let birthDate: String
    enum CodingKeys: String, CodingKey { case birthDate = "birth_date" }
}
nonisolated struct BirthDateCorrectionInsert: Encodable, Sendable {
    let userId: UUID
    let requestedDate: String
    let reason: String
    enum CodingKeys: String, CodingKey {
        case userId = "user_id", requestedDate = "requested_date", reason
    }
}
nonisolated struct HidePresenceUpdate: Encodable, Sendable {
    let hidePresence: Bool
    enum CodingKeys: String, CodingKey { case hidePresence = "hide_presence" }
}

nonisolated struct UserPostPair: Codable, Sendable {
    let userId: UUID
    let postId: UUID
    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case postId = "post_id"
    }
}

nonisolated struct FollowRow: Codable, Sendable {
    let followerId: UUID
    let followingId: UUID
    enum CodingKeys: String, CodingKey {
        case followerId = "follower_id"
        case followingId = "following_id"
    }
}

nonisolated struct BlockRow: Codable, Sendable {
    let blockerId: UUID
    let blockedId: UUID
    enum CodingKeys: String, CodingKey {
        case blockerId = "blocker_id"
        case blockedId = "blocked_id"
    }
}

nonisolated struct BlockedEntry: Codable, Identifiable, Sendable {
    let blockedId: UUID
    let blocked: Profile?
    var id: UUID { blockedId }
    enum CodingKeys: String, CodingKey {
        case blocked
        case blockedId = "blocked_id"
    }
}

nonisolated struct ReportInsert: Encodable, Sendable {
    let reporterId: UUID
    let targetUserId: UUID?
    let targetPostId: UUID?
    let reason: String
    enum CodingKeys: String, CodingKey {
        case reason
        case reporterId = "reporter_id"
        case targetUserId = "target_user_id"
        case targetPostId = "target_post_id"
    }
}

nonisolated struct Member: Codable, Hashable, Sendable {
    let userId: UUID
    let lastReadAt: Date
    var profiles: Profile?
    enum CodingKeys: String, CodingKey {
        case profiles
        case userId = "user_id"
        case lastReadAt = "last_read_at"
    }
}

nonisolated struct Conversation: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let lastMessageAt: Date
    let lastMessagePreview: String
    var kind: String? = nil
    var title: String? = nil
    var createdBy: UUID? = nil
    var conversationMembers: [Member]
    enum CodingKeys: String, CodingKey {
        case id, kind, title
        case createdBy = "created_by"
        case lastMessageAt = "last_message_at"
        case lastMessagePreview = "last_message_preview"
        case conversationMembers = "conversation_members"
    }
    var isGroup: Bool { kind == "group" }
}

nonisolated struct Message: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let conversationId: UUID
    let senderId: UUID
    let body: String
    let mediaUrl: String?
    let mediaPath: String?
    let mediaBucket: String?
    let mediaKind: String?
    var mediaThumbPath: String? = nil
    var mediaDuration: Double? = nil
    let createdAt: Date
    var sharedPostId: UUID? = nil
    var storyId: UUID? = nil
    var retractedAt: Date? = nil
    enum CodingKeys: String, CodingKey {
        case id, body
        case conversationId = "conversation_id"
        case senderId = "sender_id"
        case mediaUrl = "media_url"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
        case mediaKind = "media_kind"
        case mediaThumbPath = "media_thumb_path"
        case mediaDuration = "media_duration"
        case createdAt = "created_at"
        case sharedPostId = "shared_post_id"
        case storyId = "story_id"
        case retractedAt = "retracted_at"
    }
    var media: MediaRef? {
        MediaRef.legacy(bucket: mediaBucket, path: mediaPath, url: mediaUrl)
    }
    var isVideo: Bool { mediaKind == "video" }
    var isAudio: Bool { mediaKind == "audio" }
    /// Poster frame of a video message (same private bucket, same access rules).
    var thumb: MediaRef? {
        guard let mediaThumbPath else { return nil }
        return MediaRef(bucket: mediaBucket ?? "media", path: mediaThumbPath, publicURL: nil)
    }
}

nonisolated struct MessageInsert: Encodable, Sendable {
    let conversationId: UUID
    let senderId: UUID
    let body: String
    let mediaPath: String?
    let mediaBucket: String?
    let mediaKind: String?
    var mediaThumbPath: String? = nil
    var mediaDuration: Double? = nil
    var sharedPostId: UUID? = nil
    var storyId: UUID? = nil
    enum CodingKeys: String, CodingKey {
        case body
        case conversationId = "conversation_id"
        case senderId = "sender_id"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
        case mediaKind = "media_kind"
        case mediaThumbPath = "media_thumb_path"
        case mediaDuration = "media_duration"
        case sharedPostId = "shared_post_id"
        case storyId = "story_id"
    }
}

nonisolated struct StoryReply: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let storyId: UUID
    let userId: UUID
    let body: String
    let createdAt: Date
    let storyOwnerId: UUID
    enum CodingKeys: String, CodingKey {
        case id, body
        case storyId = "story_id"
        case userId = "user_id"
        case createdAt = "created_at"
        case storyOwnerId = "story_owner_id"
    }
}

nonisolated struct StoryReplyOwnerRow: Decodable, Sendable {
    let userId: UUID
    enum CodingKeys: String, CodingKey { case userId = "user_id" }
}

/// Legacy reply row shape derived through the stories FK when story_owner_id is not installed.
nonisolated struct StoryReplyWithStoryOwner: Decodable, Sendable {
    let id: UUID
    let storyId: UUID
    let userId: UUID
    let body: String
    let createdAt: Date
    let story: StoryReplyOwnerRow?
    enum CodingKeys: String, CodingKey {
        case id, body, story
        case storyId = "story_id"
        case userId = "user_id"
        case createdAt = "created_at"
    }
    var reply: StoryReply? {
        guard let owner = story?.userId else { return nil }
        return StoryReply(id: id, storyId: storyId, userId: userId, body: body,
                          createdAt: createdAt, storyOwnerId: owner)
    }
}

nonisolated struct StoryReplyDraftServerRow: Decodable, Sendable {
    let body: String
    let audioPath: String?
    let audioDuration: Double?
    enum CodingKeys: String, CodingKey {
        case body
        case audioPath = "audio_path"
        case audioDuration = "audio_duration"
    }
}

nonisolated struct StoryReplyDraftServerUpsert: Encodable, Sendable {
    let userId: UUID
    let storyId: UUID
    let body: String
    let audioPath: String?
    let audioDuration: Double?
    let updatedAt: Date
    enum CodingKeys: String, CodingKey {
        case body
        case userId = "user_id"
        case storyId = "story_id"
        case audioPath = "audio_path"
        case audioDuration = "audio_duration"
        case updatedAt = "updated_at"
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(userId, forKey: .userId)
        try container.encode(storyId, forKey: .storyId)
        try container.encode(body, forKey: .body)
        try container.encode(audioPath, forKey: .audioPath)
        try container.encode(audioDuration, forKey: .audioDuration)
        try container.encode(updatedAt, forKey: .updatedAt)
    }
}

nonisolated struct ReadAtUpdate: Encodable, Sendable {
    let lastReadAt: Date
    enum CodingKeys: String, CodingKey { case lastReadAt = "last_read_at" }
}

nonisolated struct AppNotification: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let userId: UUID?
    let kind: String
    let body: String
    var read: Bool
    let postId: UUID?
    let conversationId: UUID?
    let channelId: UUID?
    /// Destination exacte quand le serveur la connaissait (migration 41) : invitation de jeu
    /// (match 1v1 ou salon), live concerné. NULL sur les anciennes lignes.
    let matchId: UUID?
    let roomId: UUID?
    let liveId: UUID?
    var storyId: UUID? = nil
    var storyCommentId: UUID? = nil
    let createdAt: Date
    var actor: Profile?
    enum CodingKeys: String, CodingKey {
        case id, kind, body, read, actor
        case userId = "user_id"
        case postId = "post_id"
        case conversationId = "conversation_id"
        case channelId = "channel_id"
        case matchId = "match_id"
        case roomId = "room_id"
        case liveId = "live_id"
        case storyId = "story_id"
        case storyCommentId = "story_comment_id"
        case createdAt = "created_at"
    }
}

nonisolated struct ReadFlag: Encodable, Sendable { let read: Bool }

nonisolated struct PrivateProfile: Codable, Sendable {
    let id: UUID
    var birthDate: String?
    var notifyLikes: Bool
    var notifyComments: Bool
    var notifyFollows: Bool
    var notifyMessages: Bool
    var hidePresence: Bool? = nil
    var notifyMentions: Bool? = nil
    var notifyLive: Bool? = nil
    var notifyChannels: Bool? = nil
    enum CodingKeys: String, CodingKey {
        case id
        case birthDate = "birth_date"
        case notifyLikes = "notify_likes"
        case notifyComments = "notify_comments"
        case notifyFollows = "notify_follows"
        case notifyMessages = "notify_messages"
        case hidePresence = "hide_presence"
        case notifyMentions = "notify_mentions"
        case notifyLive = "notify_live"
        case notifyChannels = "notify_channels"
    }
}

nonisolated struct NotificationPrefsUpdate: Encodable, Sendable {
    let notifyLikes: Bool
    let notifyComments: Bool
    let notifyFollows: Bool
    let notifyMessages: Bool
    enum CodingKeys: String, CodingKey {
        case notifyLikes = "notify_likes"
        case notifyComments = "notify_comments"
        case notifyFollows = "notify_follows"
        case notifyMessages = "notify_messages"
    }
}

nonisolated struct ProfileUpdate: Encodable, Sendable {
    let username: String
    let firstName: String
    let lastName: String
    let displayName: String
    let bio: String
    let avatarUrl: String?
    let bannerUrl: String?
    let showLocation: Bool
    let isPrivate: Bool
    let spokenLanguages: [String]
    let learningLanguages: [String]
    let timezone: String
    let updatedAt: Date
    enum CodingKeys: String, CodingKey {
        case username, bio, timezone
        case spokenLanguages = "spoken_languages"
        case learningLanguages = "learning_languages"
        case firstName = "first_name"
        case lastName = "last_name"
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
        case bannerUrl = "banner_url"
        case showLocation = "show_location"
        case isPrivate = "is_private"
        case updatedAt = "updated_at"
    }
}

nonisolated struct AvatarUpdate: Encodable, Sendable {
    let avatarUrl: String
    enum CodingKeys: String, CodingKey { case avatarUrl = "avatar_url" }
}

nonisolated struct UsernameParams: Encodable, Sendable { let candidate: String }
nonisolated struct OtherUserParams: Encodable, Sendable { let other: UUID }
nonisolated struct TargetParams: Encodable, Sendable { let target: UUID }
nonisolated struct DeleteAccountResponse: Decodable, Sendable { let deleted: Bool }

/// Relative French timestamps: "il y a 2 h".
func relativeTime(_ date: Date) -> String {
    let formatter = RelativeDateTimeFormatter()
    formatter.locale = Locale(identifier: "fr_FR")
    formatter.unitsStyle = .short
    return formatter.localizedString(for: date, relativeTo: Date())
}

/// "12,4 k" style compact counts.
func compactCount(_ n: Int) -> String {
    n.formatted(.number.notation(.compactName).locale(Locale(identifier: "fr_FR")))
}

func extractHashtags(_ text: String) -> [String] {
    let pattern = "#([\\p{L}0-9_]{1,40})"
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let ns = text as NSString
    let tags = regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
        ns.substring(with: $0.range(at: 1)).lowercased()
    }
    var seen = Set<String>()
    return tags.filter { seen.insert($0).inserted }
}

func extractMentions(_ text: String) -> [String] {
    let pattern = "@([a-z0-9._]{3,30})"
    guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
    let ns = text as NSString
    let names = regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
        ns.substring(with: $0.range(at: 1)).lowercased()
    }
    var seen = Set<String>()
    return names.filter { seen.insert($0).inserted }
}
