-- 2026-11-08 audit fix #1 (critical): the API roles had NO SELECT/INSERT/UPDATE/DELETE privileges
-- on any public table, so every app query failed with "permission denied" (42501).
-- Least-privilege grants: signed-in users only, column-limited writes. RLS still applies on top.

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon;
GRANT ALL ON ALL TABLES IN SCHEMA public TO service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;

GRANT SELECT ON public.profiles, public.private_profiles, public.follows, public.posts, public.likes,
  public.saves, public.comments, public.stories, public.story_reactions, public.blocks, public.reports,
  public.conversations, public.conversation_members, public.messages, public.notifications
  TO authenticated;

-- profiles: rows are created by the auth trigger. Country, city, language, verification and
-- timestamps of creation cannot be changed from the app.
GRANT UPDATE (username, first_name, last_name, display_name, bio, avatar_url, banner_url,
  show_location, is_private, updated_at) ON public.profiles TO authenticated;

GRANT UPDATE (notify_likes, notify_comments, notify_follows, notify_messages, updated_at)
  ON public.private_profiles TO authenticated;

GRANT INSERT (user_id, kind, caption, media_url, media_path, hashtags, tagged_usernames, visibility, allow_download)
  ON public.posts TO authenticated;
GRANT DELETE ON public.posts TO authenticated;

GRANT INSERT (user_id, post_id), DELETE ON public.likes TO authenticated;
GRANT INSERT (user_id, post_id), DELETE ON public.saves TO authenticated;
GRANT INSERT (follower_id, following_id), DELETE ON public.follows TO authenticated;
GRANT INSERT (blocker_id, blocked_id), DELETE ON public.blocks TO authenticated;
GRANT INSERT (post_id, user_id, body), DELETE ON public.comments TO authenticated;
GRANT INSERT (user_id, media_url, media_path, kind, visibility), DELETE ON public.stories TO authenticated;
GRANT INSERT (story_id, user_id, emoji) ON public.story_reactions TO authenticated;
GRANT INSERT (reporter_id, target_user_id, target_post_id, reason) ON public.reports TO authenticated;
GRANT INSERT (conversation_id, sender_id, body, media_url, media_kind) ON public.messages TO authenticated;
-- Only the read marker can change: closes a hole where a member could rewrite conversation_id
-- of their own membership row and join someone else's conversation.
GRANT UPDATE (last_read_at) ON public.conversation_members TO authenticated;
GRANT UPDATE (read), DELETE ON public.notifications TO authenticated;
