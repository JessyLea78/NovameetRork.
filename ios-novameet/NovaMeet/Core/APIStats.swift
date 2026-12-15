import Foundation
import Supabase

nonisolated struct TopPostStat: Decodable, Sendable, Identifiable, Hashable {
    let id: UUID
    let kind: String
    let caption: String?
    let view_count: Int?
    let like_count: Int?
    let comment_count: Int?
}

/// Real counters returned by the `profile_stats` RPC (no estimate, no fake engagement).
nonisolated struct ProfileStats: Decodable, Sendable, Hashable {
    var post_views: Int = 0
    var video_views: Int = 0
    var profile_visits: Int = 0
    var followers: Int = 0
    var following: Int = 0
    var new_followers: Int = 0
    var likes: Int = 0
    var comments: Int = 0
    var shares: Int = 0
    var posts: Int = 0
    var top_posts: [TopPostStat] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        post_views = (try? c.decode(Int.self, forKey: .post_views)) ?? 0
        video_views = (try? c.decode(Int.self, forKey: .video_views)) ?? 0
        profile_visits = (try? c.decode(Int.self, forKey: .profile_visits)) ?? 0
        followers = (try? c.decode(Int.self, forKey: .followers)) ?? 0
        following = (try? c.decode(Int.self, forKey: .following)) ?? 0
        new_followers = (try? c.decode(Int.self, forKey: .new_followers)) ?? 0
        likes = (try? c.decode(Int.self, forKey: .likes)) ?? 0
        comments = (try? c.decode(Int.self, forKey: .comments)) ?? 0
        shares = (try? c.decode(Int.self, forKey: .shares)) ?? 0
        posts = (try? c.decode(Int.self, forKey: .posts)) ?? 0
        top_posts = (try? c.decode([TopPostStat].self, forKey: .top_posts)) ?? []
    }

    enum CodingKeys: String, CodingKey {
        case post_views, video_views, profile_visits, followers, following, new_followers, likes, comments, shares, posts, top_posts
    }

    /// Interactions / views, in percent. 0 when nothing was seen yet.
    var engagement: Double {
        let views = post_views + video_views
        guard views > 0 else { return 0 }
        return Double(likes + comments + shares) / Double(views) * 100
    }

    static func + (a: ProfileStats, b: ProfileStats) -> ProfileStats {
        var r = ProfileStats()
        r.post_views = a.post_views + b.post_views
        r.video_views = a.video_views + b.video_views
        r.profile_visits = a.profile_visits + b.profile_visits
        r.followers = a.followers + b.followers
        r.following = a.following + b.following
        r.new_followers = a.new_followers + b.new_followers
        r.likes = a.likes + b.likes
        r.comments = a.comments + b.comments
        r.shares = a.shares + b.shares
        r.posts = a.posts + b.posts
        r.top_posts = (a.top_posts + b.top_posts)
            .sorted { (($0.like_count ?? 0) + ($0.comment_count ?? 0)) > (($1.like_count ?? 0) + ($1.comment_count ?? 0)) }
            .prefix(5).map { $0 }
        return r
    }
}

extension API {
    /// Counts one visit per visitor and day (server deduplicates). Never blocks the UI.
    static func recordProfileVisit(_ profile: UUID) async {
        _ = try? await db.rpc("record_profile_visit", params: ["p_profile": profile.uuidString]).execute()
    }

    /// Counts a real share (link copied or share sheet opened).
    static func recordPostShare(_ post: UUID) async {
        _ = try? await db.rpc("record_post_share", params: ["p_post": post.uuidString]).execute()
    }

    static func profileStats(_ profile: UUID, days: Int) async throws -> ProfileStats {
        struct P: Encodable, Sendable { let p_profile: String; let p_days: Int }
        return try await db.rpc("profile_stats", params: P(p_profile: profile.uuidString, p_days: days)).execute().value
    }

    static func ownerNetworkStats(days: Int) async throws -> ProfileStats {
        struct P: Encodable, Sendable { let p_days: Int }
        return try await db.rpc("owner_network_stats", params: P(p_days: days)).execute().value
    }
}
