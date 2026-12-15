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
    /// Carousel items loaded separately (one grouped query via PostEngagement), not a posts column.
    var mediaList: [PostMedia]? = nil

    enum CodingKeys: String, CodingKey {
        case id, kind, caption, hashtags, visibility, author
        case pinnedAt = "pinned_at"
        case commentsPolicy = "comments_policy"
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
        guard mediaPath != nil || mediaUrl != nil else { return nil }
        return MediaRef(bucket: mediaBucket ?? "media", path: mediaPath, publicURL: mediaUrl)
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
    let visibility: String
    let allowDownload: Bool
    var showOnProfile: Bool = true
    var mediaFit: String = "original"
    var mediaAspect: Double? = nil

    enum CodingKeys: String, CodingKey {
        case kind, caption, hashtags, visibility
        case userId = "user_id"
        case mediaUrl = "media_url"
        case mediaPath = "media_path"
        case mediaBucket = "media_bucket"
        case taggedUsernames = "tagged_usernames"
        case allowDownload = "allow_download"
        case showOnProfile = "show_on_profile"
        case mediaFit = "media_fit"
        case mediaAspect = "media_aspect"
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
    var media: MediaRef { MediaRef(bucket: mediaBucket ?? "media", path: mediaPath, publicURL: mediaUrl) }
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
    var durationSeconds: Double? = nil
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
        case clipStart = "clip_start"
    }
    var media: MediaRef { MediaRef(bucket: mediaBucket ?? "media", path: mediaPath, publicURL: mediaUrl) }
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
    enum CodingKeys: String, CodingKey {
        case id, body, author
        case postId = "post_id"
        case userId = "user_id"
        case createdAt = "created_at"
        case parentId = "parent_id"
        case likeCount = "like_count"
        case editedAt = "edited_at"
    }
}

nonisolated struct CommentInsert: Encodable, Sendable {
    let postId: UUID
    let userId: UUID
    let body: String
    var parentId: UUID? = nil
    enum CodingKeys: String, CodingKey {
        case body
        case postId = "post_id"
        case userId = "user_id"
        case parentId = "parent_id"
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
    }
    var media: MediaRef? {
        guard mediaPath != nil || mediaUrl != nil else { return nil }
        return MediaRef(bucket: mediaBucket ?? "media", path: mediaPath, publicURL: mediaUrl)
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
