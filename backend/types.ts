/* eslint-disable */
// AUTO-GENERATED — DO NOT EDIT
// Run migrations to regenerate.

export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "14.18"
  }
  public: {
    Tables: {
      _acting_backup: {
        Row: {
          cmd: string | null
          def: string | null
          kind: string | null
          name: string | null
          qual: string | null
          saved_at: string | null
          schema_name: string | null
          table_name: string | null
          with_check: string | null
        }
        ComputedFields: never
        Insert: {
          cmd?: string | null
          def?: string | null
          kind?: string | null
          name?: string | null
          qual?: string | null
          saved_at?: string | null
          schema_name?: string | null
          table_name?: string | null
          with_check?: string | null
        }
        Update: {
          cmd?: string | null
          def?: string | null
          kind?: string | null
          name?: string | null
          qual?: string | null
          saved_at?: string | null
          schema_name?: string | null
          table_name?: string | null
          with_check?: string | null
        }
        Relationships: []
      }
      app_roles: {
        Row: {
          founder_number: number | null
          granted_at: string
          role: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          founder_number?: number | null
          granted_at?: string
          role: string
          user_id: string
        }
        Update: {
          founder_number?: number | null
          granted_at?: string
          role?: string
          user_id?: string
        }
        Relationships: []
      }
      birth_date_corrections: {
        Row: {
          created_at: string
          id: string
          reason: string
          requested_date: string
          reviewed_at: string | null
          status: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          reason: string
          requested_date: string
          reviewed_at?: string | null
          status?: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          reason?: string
          requested_date?: string
          reviewed_at?: string | null
          status?: string
          user_id?: string
        }
        Relationships: []
      }
      blocks: {
        Row: {
          blocked_id: string
          blocker_id: string
          created_at: string
        }
        ComputedFields: never
        Insert: {
          blocked_id: string
          blocker_id: string
          created_at?: string
        }
        Update: {
          blocked_id?: string
          blocker_id?: string
          created_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "blocks_blocked_id_fkey"
            columns: ["blocked_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "blocks_blocker_id_fkey"
            columns: ["blocker_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      call_signals: {
        Row: {
          call_id: string
          created_at: string
          id: string
          kind: string
          payload: NonNullable<Json>
          sender_id: string
        }
        ComputedFields: never
        Insert: {
          call_id: string
          created_at?: string
          id?: string
          kind: string
          payload: NonNullable<Json>
          sender_id?: string
        }
        Update: {
          call_id?: string
          created_at?: string
          id?: string
          kind?: string
          payload?: NonNullable<Json>
          sender_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "call_signals_call_id_fkey"
            columns: ["call_id"]
            isOneToOne: false
            referencedRelation: "calls"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "call_signals_sender_id_fkey"
            columns: ["sender_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      calls: {
        Row: {
          answered_at: string | null
          callee_id: string
          caller_id: string
          conversation_id: string
          created_at: string
          ended_at: string | null
          heartbeat_at: string
          id: string
          kind: string
          status: string
        }
        ComputedFields: never
        Insert: {
          answered_at?: string | null
          callee_id: string
          caller_id: string
          conversation_id: string
          created_at?: string
          ended_at?: string | null
          heartbeat_at?: string
          id?: string
          kind: string
          status?: string
        }
        Update: {
          answered_at?: string | null
          callee_id?: string
          caller_id?: string
          conversation_id?: string
          created_at?: string
          ended_at?: string | null
          heartbeat_at?: string
          id?: string
          kind?: string
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "calls_callee_id_fkey"
            columns: ["callee_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calls_caller_id_fkey"
            columns: ["caller_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calls_conversation_id_fkey"
            columns: ["conversation_id"]
            isOneToOne: false
            referencedRelation: "conversations"
            referencedColumns: ["id"]
          },
        ]
      }
      certification_access_log: {
        Row: {
          accessed_by: string
          at: string
          id: number
          request_id: string
        }
        ComputedFields: never
        Insert: {
          accessed_by: string
          at?: string
          id?: number
          request_id: string
        }
        Update: {
          accessed_by?: string
          at?: string
          id?: number
          request_id?: string
        }
        Relationships: []
      }
      certification_requests: {
        Row: {
          adult_confirmed: boolean
          created_at: string
          document_path: string | null
          id: string
          reviewed_at: string | null
          reviewed_by: string | null
          status: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          adult_confirmed?: boolean
          created_at?: string
          document_path?: string | null
          id?: string
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          user_id?: string
        }
        Update: {
          adult_confirmed?: boolean
          created_at?: string
          document_path?: string | null
          id?: string
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          user_id?: string
        }
        Relationships: []
      }
      channel_members: {
        Row: {
          channel_id: string
          joined_at: string
          role: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          channel_id: string
          joined_at?: string
          role?: string
          user_id: string
        }
        Update: {
          channel_id?: string
          joined_at?: string
          role?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "channel_members_channel_id_fkey"
            columns: ["channel_id"]
            isOneToOne: false
            referencedRelation: "channels"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "channel_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      channel_posts: {
        Row: {
          author_id: string
          body: string
          channel_id: string
          created_at: string
          id: string
          media_path: string | null
          media_url: string | null
        }
        ComputedFields: never
        Insert: {
          author_id?: string
          body: string
          channel_id: string
          created_at?: string
          id?: string
          media_path?: string | null
          media_url?: string | null
        }
        Update: {
          author_id?: string
          body?: string
          channel_id?: string
          created_at?: string
          id?: string
          media_path?: string | null
          media_url?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "channel_posts_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "channel_posts_channel_id_fkey"
            columns: ["channel_id"]
            isOneToOne: false
            referencedRelation: "channels"
            referencedColumns: ["id"]
          },
        ]
      }
      channels: {
        Row: {
          created_at: string
          description: string | null
          id: string
          owner_id: string
          title: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description?: string | null
          id?: string
          owner_id?: string
          title: string
        }
        Update: {
          created_at?: string
          description?: string | null
          id?: string
          owner_id?: string
          title?: string
        }
        Relationships: [
          {
            foreignKeyName: "channels_owner_id_fkey"
            columns: ["owner_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      close_friends: {
        Row: {
          created_at: string
          friend_id: string
          owner_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          friend_id: string
          owner_id?: string
        }
        Update: {
          created_at?: string
          friend_id?: string
          owner_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "close_friends_friend_id_fkey"
            columns: ["friend_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "close_friends_owner_id_fkey"
            columns: ["owner_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      comment_likes: {
        Row: {
          comment_id: string
          created_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          comment_id: string
          created_at?: string
          user_id: string
        }
        Update: {
          comment_id?: string
          created_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "comment_likes_comment_id_fkey"
            columns: ["comment_id"]
            isOneToOne: false
            referencedRelation: "comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "comment_likes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      comments: {
        Row: {
          body: string
          created_at: string
          edited_at: string | null
          id: string
          like_count: number
          media_bucket: string | null
          media_duration: number | null
          media_path: string | null
          parent_id: string | null
          post_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          body: string
          created_at?: string
          edited_at?: string | null
          id?: string
          like_count?: number
          media_bucket?: string | null
          media_duration?: number | null
          media_path?: string | null
          parent_id?: string | null
          post_id: string
          user_id: string
        }
        Update: {
          body?: string
          created_at?: string
          edited_at?: string | null
          id?: string
          like_count?: number
          media_bucket?: string | null
          media_duration?: number | null
          media_path?: string | null
          parent_id?: string | null
          post_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "comments_parent_id_fkey"
            columns: ["parent_id"]
            isOneToOne: false
            referencedRelation: "comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "comments_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "comments_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      conversation_members: {
        Row: {
          conversation_id: string
          joined_at: string
          last_read_at: string
          role: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          conversation_id: string
          joined_at?: string
          last_read_at?: string
          role?: string
          user_id: string
        }
        Update: {
          conversation_id?: string
          joined_at?: string
          last_read_at?: string
          role?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "conversation_members_conversation_id_fkey"
            columns: ["conversation_id"]
            isOneToOne: false
            referencedRelation: "conversations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "conversation_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      conversations: {
        Row: {
          created_at: string
          created_by: string | null
          id: string
          kind: string
          last_message_at: string
          last_message_preview: string
          title: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          id?: string
          kind?: string
          last_message_at?: string
          last_message_preview?: string
          title?: string | null
        }
        Update: {
          created_at?: string
          created_by?: string | null
          id?: string
          kind?: string
          last_message_at?: string
          last_message_preview?: string
          title?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "conversations_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      editorial_posts: {
        Row: {
          caption: string | null
          created_at: string
          id: string
          kind: string
          license: string
          media_url: string | null
          profile_id: string
          source: string
        }
        ComputedFields: never
        Insert: {
          caption?: string | null
          created_at?: string
          id?: string
          kind?: string
          license: string
          media_url?: string | null
          profile_id: string
          source: string
        }
        Update: {
          caption?: string | null
          created_at?: string
          id?: string
          kind?: string
          license?: string
          media_url?: string | null
          profile_id?: string
          source?: string
        }
        Relationships: [
          {
            foreignKeyName: "editorial_posts_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "editorial_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      editorial_profiles: {
        Row: {
          active: boolean
          avatar_url: string | null
          bio: string | null
          country: string | null
          created_at: string
          display_name: string
          handle: string
          id: string
          profile_id: string | null
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          avatar_url?: string | null
          bio?: string | null
          country?: string | null
          created_at?: string
          display_name: string
          handle: string
          id?: string
          profile_id?: string | null
        }
        Update: {
          active?: boolean
          avatar_url?: string | null
          bio?: string | null
          country?: string | null
          created_at?: string
          display_name?: string
          handle?: string
          id?: string
          profile_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "editorial_profiles_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      editorial_reclassification_log: {
        Row: {
          created_at: string | null
          old_show_on_profile: boolean | null
          old_visibility: string | null
          post_id: string
          reason: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string | null
          old_show_on_profile?: boolean | null
          old_visibility?: string | null
          post_id: string
          reason?: string | null
        }
        Update: {
          created_at?: string | null
          old_show_on_profile?: boolean | null
          old_visibility?: string | null
          post_id?: string
          reason?: string | null
        }
        Relationships: []
      }
      feature_flags: {
        Row: {
          enabled: boolean
          key: string
          note: string | null
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          enabled?: boolean
          key: string
          note?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          enabled?: boolean
          key?: string
          note?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: []
      }
      feed_preferences: {
        Row: {
          hidden_profiles: string[]
          mode: string
          muted_hashtags: string[]
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          hidden_profiles?: string[]
          mode?: string
          muted_hashtags?: string[]
          updated_at?: string
          user_id?: string
        }
        Update: {
          hidden_profiles?: string[]
          mode?: string
          muted_hashtags?: string[]
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "feed_preferences_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      follows: {
        Row: {
          created_at: string
          follower_id: string
          following_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          follower_id: string
          following_id: string
        }
        Update: {
          created_at?: string
          follower_id?: string
          following_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "follows_follower_id_fkey"
            columns: ["follower_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "follows_following_id_fkey"
            columns: ["following_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      founder_invitations: {
        Row: {
          created_at: string
          created_by: string
          expires_at: string
          id: string
          note: string | null
          revoked_at: string | null
          token_hash: string
          used_at: string | null
          used_by: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by: string
          expires_at?: string
          id?: string
          note?: string | null
          revoked_at?: string | null
          token_hash: string
          used_at?: string | null
          used_by?: string | null
        }
        Update: {
          created_at?: string
          created_by?: string
          expires_at?: string
          id?: string
          note?: string | null
          revoked_at?: string | null
          token_hash?: string
          used_at?: string | null
          used_by?: string | null
        }
        Relationships: []
      }
      game_history: {
        Row: {
          detail: NonNullable<Json>
          end_reason: string | null
          finished_at: string
          game: string
          id: string
          participants: string[]
          results: NonNullable<Json>
          sequence: number
          source_id: string
          source_kind: string
          started_at: string
          winner_id: string | null
        }
        Insert: {
          detail?: NonNullable<Json>
          end_reason?: string | null
          finished_at?: string
          game: string
          id?: string
          participants: string[]
          results?: NonNullable<Json>
          sequence?: number
          source_id: string
          source_kind: string
          started_at: string
          winner_id?: string | null
        }
        Update: {
          detail?: NonNullable<Json>
          end_reason?: string | null
          finished_at?: string
          game?: string
          id?: string
          participants?: string[]
          results?: NonNullable<Json>
          sequence?: number
          source_id?: string
          source_kind?: string
          started_at?: string
          winner_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "game_history_winner_id_fkey"
            columns: ["winner_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      game_matches: {
        Row: {
          created_at: string
          end_reason: string | null
          game: string
          guest_id: string
          host_id: string
          id: string
          last_move_at: string
          move_count: number
          state: NonNullable<Json>
          status: string
          turn_id: string | null
          winner_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          end_reason?: string | null
          game: string
          guest_id: string
          host_id: string
          id?: string
          last_move_at?: string
          move_count?: number
          state?: NonNullable<Json>
          status?: string
          turn_id?: string | null
          winner_id?: string | null
        }
        Update: {
          created_at?: string
          end_reason?: string | null
          game?: string
          guest_id?: string
          host_id?: string
          id?: string
          last_move_at?: string
          move_count?: number
          state?: NonNullable<Json>
          status?: string
          turn_id?: string | null
          winner_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "game_matches_guest_id_fkey"
            columns: ["guest_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "game_matches_host_id_fkey"
            columns: ["host_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      game_room_players: {
        Row: {
          joined_at: string | null
          last_seen: string
          room_id: string
          score: number
          seat: number
          status: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          joined_at?: string | null
          last_seen?: string
          room_id: string
          score?: number
          seat: number
          status?: string
          user_id: string
        }
        Update: {
          joined_at?: string | null
          last_seen?: string
          room_id?: string
          score?: number
          seat?: number
          status?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "game_room_players_room_id_fkey"
            columns: ["room_id"]
            isOneToOne: false
            referencedRelation: "game_rooms"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "game_room_players_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      game_room_private: {
        Row: {
          data: NonNullable<Json>
          room_id: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          data?: NonNullable<Json>
          room_id: string
          updated_at?: string
          user_id: string
        }
        Update: {
          data?: NonNullable<Json>
          room_id?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "game_room_private_room_id_fkey"
            columns: ["room_id"]
            isOneToOne: false
            referencedRelation: "game_rooms"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "game_room_private_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      game_room_secrets: {
        Row: {
          data: NonNullable<Json>
          room_id: string
        }
        ComputedFields: never
        Insert: {
          data?: NonNullable<Json>
          room_id: string
        }
        Update: {
          data?: NonNullable<Json>
          room_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "game_room_secrets_room_id_fkey"
            columns: ["room_id"]
            isOneToOne: true
            referencedRelation: "game_rooms"
            referencedColumns: ["id"]
          },
        ]
      }
      game_rooms: {
        Row: {
          created_at: string
          end_reason: string | null
          game: string
          host_id: string
          id: string
          last_move_at: string
          max_players: number
          settings: NonNullable<Json>
          started_at: string | null
          state: NonNullable<Json>
          status: string
          turn_seat: number | null
          version: number
          winner_id: string | null
          winner_seat: number | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          end_reason?: string | null
          game: string
          host_id: string
          id?: string
          last_move_at?: string
          max_players?: number
          settings?: NonNullable<Json>
          started_at?: string | null
          state?: NonNullable<Json>
          status?: string
          turn_seat?: number | null
          version?: number
          winner_id?: string | null
          winner_seat?: number | null
        }
        Update: {
          created_at?: string
          end_reason?: string | null
          game?: string
          host_id?: string
          id?: string
          last_move_at?: string
          max_players?: number
          settings?: NonNullable<Json>
          started_at?: string | null
          state?: NonNullable<Json>
          status?: string
          turn_seat?: number | null
          version?: number
          winner_id?: string | null
          winner_seat?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "game_rooms_host_id_fkey"
            columns: ["host_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      game_rps_picks: {
        Row: {
          match_id: string
          pick: string
          round: number
          user_id: string
        }
        ComputedFields: never
        Insert: {
          match_id: string
          pick: string
          round: number
          user_id: string
        }
        Update: {
          match_id?: string
          pick?: string
          round?: number
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "game_rps_picks_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "game_matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "game_rps_picks_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      game_scores: {
        Row: {
          best: number
          game: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          best: number
          game: string
          updated_at?: string
          user_id: string
        }
        Update: {
          best?: number
          game?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "game_scores_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      highlight_items: {
        Row: {
          created_at: string
          highlight_id: string
          position: number
          story_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          highlight_id: string
          position: number
          story_id: string
        }
        Update: {
          created_at?: string
          highlight_id?: string
          position?: number
          story_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "highlight_items_highlight_id_fkey"
            columns: ["highlight_id"]
            isOneToOne: false
            referencedRelation: "story_highlights"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "highlight_items_story_id_fkey"
            columns: ["story_id"]
            isOneToOne: false
            referencedRelation: "stories"
            referencedColumns: ["id"]
          },
        ]
      }
      likes: {
        Row: {
          created_at: string
          post_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          post_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          post_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "likes_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "likes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      live_bans: {
        Row: {
          banned_by: string
          created_at: string
          live_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          banned_by: string
          created_at?: string
          live_id: string
          user_id: string
        }
        Update: {
          banned_by?: string
          created_at?: string
          live_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "live_bans_banned_by_fkey"
            columns: ["banned_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "live_bans_live_id_fkey"
            columns: ["live_id"]
            isOneToOne: false
            referencedRelation: "lives"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "live_bans_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      live_comments: {
        Row: {
          body: string
          created_at: string
          id: string
          live_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          body: string
          created_at?: string
          id?: string
          live_id: string
          user_id: string
        }
        Update: {
          body?: string
          created_at?: string
          id?: string
          live_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "live_comments_live_id_fkey"
            columns: ["live_id"]
            isOneToOne: false
            referencedRelation: "lives"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "live_comments_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      live_participants: {
        Row: {
          comments_muted: boolean
          joined_at: string
          live_id: string
          role: string
          status: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          comments_muted?: boolean
          joined_at?: string
          live_id: string
          role: string
          status?: string
          user_id: string
        }
        Update: {
          comments_muted?: boolean
          joined_at?: string
          live_id?: string
          role?: string
          status?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "live_participants_live_id_fkey"
            columns: ["live_id"]
            isOneToOne: false
            referencedRelation: "lives"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "live_participants_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      live_reactions: {
        Row: {
          created_at: string
          emoji: string
          id: string
          live_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          emoji: string
          id?: string
          live_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          emoji?: string
          id?: string
          live_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "live_reactions_live_id_fkey"
            columns: ["live_id"]
            isOneToOne: false
            referencedRelation: "lives"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "live_reactions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      live_signals: {
        Row: {
          created_at: string
          from_user_id: string
          id: string
          kind: string
          live_id: string
          payload: NonNullable<Json>
          to_user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          from_user_id?: string
          id?: string
          kind: string
          live_id: string
          payload: NonNullable<Json>
          to_user_id: string
        }
        Update: {
          created_at?: string
          from_user_id?: string
          id?: string
          kind?: string
          live_id?: string
          payload?: NonNullable<Json>
          to_user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "live_signals_from_user_id_fkey"
            columns: ["from_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "live_signals_live_id_fkey"
            columns: ["live_id"]
            isOneToOne: false
            referencedRelation: "lives"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "live_signals_to_user_id_fkey"
            columns: ["to_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      lives: {
        Row: {
          comments_enabled: boolean
          created_at: string
          ended_at: string | null
          host_id: string
          id: string
          kind: string
          max_viewers: number
          started_at: string
          status: string
          title: string
        }
        ComputedFields: never
        Insert: {
          comments_enabled?: boolean
          created_at?: string
          ended_at?: string | null
          host_id: string
          id?: string
          kind?: string
          max_viewers?: number
          started_at?: string
          status?: string
          title: string
        }
        Update: {
          comments_enabled?: boolean
          created_at?: string
          ended_at?: string | null
          host_id?: string
          id?: string
          kind?: string
          max_viewers?: number
          started_at?: string
          status?: string
          title?: string
        }
        Relationships: [
          {
            foreignKeyName: "lives_host_id_fkey"
            columns: ["host_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      login_history: {
        Row: {
          at: string
          device: string | null
          id: number
          user_id: string
        }
        ComputedFields: never
        Insert: {
          at?: string
          device?: string | null
          id?: number
          user_id?: string
        }
        Update: {
          at?: string
          device?: string | null
          id?: number
          user_id?: string
        }
        Relationships: []
      }
      mentions: {
        Row: {
          created_at: string
          mentioned_by: string
          mentioned_user_id: string
          post_id: string
          username: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          mentioned_by: string
          mentioned_user_id: string
          post_id: string
          username: string
        }
        Update: {
          created_at?: string
          mentioned_by?: string
          mentioned_user_id?: string
          post_id?: string
          username?: string
        }
        Relationships: [
          {
            foreignKeyName: "mentions_mentioned_by_fkey"
            columns: ["mentioned_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mentions_mentioned_user_id_fkey"
            columns: ["mentioned_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mentions_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
        ]
      }
      messages: {
        Row: {
          body: string
          conversation_id: string
          created_at: string
          id: string
          media_bucket: string
          media_duration: number | null
          media_kind: string | null
          media_path: string | null
          media_thumb_path: string | null
          media_url: string | null
          sender_id: string
          shared_post_id: string | null
          story_id: string | null
        }
        ComputedFields: never
        Insert: {
          body?: string
          conversation_id: string
          created_at?: string
          id?: string
          media_bucket?: string
          media_duration?: number | null
          media_kind?: string | null
          media_path?: string | null
          media_thumb_path?: string | null
          media_url?: string | null
          sender_id: string
          shared_post_id?: string | null
          story_id?: string | null
        }
        Update: {
          body?: string
          conversation_id?: string
          created_at?: string
          id?: string
          media_bucket?: string
          media_duration?: number | null
          media_kind?: string | null
          media_path?: string | null
          media_thumb_path?: string | null
          media_url?: string | null
          sender_id?: string
          shared_post_id?: string | null
          story_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "messages_conversation_id_fkey"
            columns: ["conversation_id"]
            isOneToOne: false
            referencedRelation: "conversations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "messages_sender_id_fkey"
            columns: ["sender_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "messages_shared_post_id_fkey"
            columns: ["shared_post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "messages_story_id_fkey"
            columns: ["story_id"]
            isOneToOne: false
            referencedRelation: "stories"
            referencedColumns: ["id"]
          },
        ]
      }
      notifications: {
        Row: {
          actor_id: string | null
          body: string
          channel_id: string | null
          conversation_id: string | null
          created_at: string
          id: string
          kind: string
          live_id: string | null
          match_id: string | null
          post_id: string | null
          read: boolean
          room_id: string | null
          story_id: string | null
          story_comment_id: string | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          actor_id?: string | null
          body?: string
          channel_id?: string | null
          conversation_id?: string | null
          created_at?: string
          id?: string
          kind: string
          live_id?: string | null
          match_id?: string | null
          post_id?: string | null
          read?: boolean
          room_id?: string | null
          story_id?: string | null
          story_comment_id?: string | null
          user_id: string
        }
        Update: {
          actor_id?: string | null
          body?: string
          channel_id?: string | null
          conversation_id?: string | null
          created_at?: string
          id?: string
          kind?: string
          live_id?: string | null
          match_id?: string | null
          post_id?: string | null
          read?: boolean
          room_id?: string | null
          story_id?: string | null
          story_comment_id?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "notifications_actor_id_fkey"
            columns: ["actor_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_conversation_id_fkey"
            columns: ["conversation_id"]
            isOneToOne: false
            referencedRelation: "conversations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_live_id_fkey"
            columns: ["live_id"]
            isOneToOne: false
            referencedRelation: "lives"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "game_matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_room_id_fkey"
            columns: ["room_id"]
            isOneToOne: false
            referencedRelation: "game_rooms"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_story_id_fkey"
            columns: ["story_id"]
            isOneToOne: false
            referencedRelation: "stories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_story_comment_id_fkey"
            columns: ["story_comment_id"]
            isOneToOne: false
            referencedRelation: "story_comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      nova_coin_ledger: {
        Row: {
          created_at: string
          delta: number
          id: number
          idempotency_key: string | null
          reason: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          delta: number
          id?: number
          idempotency_key?: string | null
          reason: string
          user_id: string
        }
        Update: {
          created_at?: string
          delta?: number
          id?: number
          idempotency_key?: string | null
          reason?: string
          user_id?: string
        }
        Relationships: []
      }
      post_collaborators: {
        Row: {
          created_at: string
          invited_by: string
          post_id: string
          status: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          invited_by: string
          post_id: string
          status?: string
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          invited_by?: string
          post_id?: string
          status?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "post_collaborators_invited_by_fkey"
            columns: ["invited_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "post_collaborators_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "post_collaborators_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      post_drafts: {
        Row: {
          caption: string | null
          created_at: string
          id: string
          kind: string
          media_bucket: string | null
          media_path: string | null
          media_url: string | null
          payload: NonNullable<Json>
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          caption?: string | null
          created_at?: string
          id?: string
          kind?: string
          media_bucket?: string | null
          media_path?: string | null
          media_url?: string | null
          payload?: NonNullable<Json>
          updated_at?: string
          user_id?: string
        }
        Update: {
          caption?: string | null
          created_at?: string
          id?: string
          kind?: string
          media_bucket?: string | null
          media_path?: string | null
          media_url?: string | null
          payload?: NonNullable<Json>
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "post_drafts_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      post_media: {
        Row: {
          created_at: string
          height: number | null
          id: string
          kind: string
          media_bucket: string | null
          media_path: string | null
          media_url: string | null
          position: number
          post_id: string
          width: number | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          height?: number | null
          id?: string
          kind: string
          media_bucket?: string | null
          media_path?: string | null
          media_url?: string | null
          position: number
          post_id: string
          width?: number | null
        }
        Update: {
          created_at?: string
          height?: number | null
          id?: string
          kind?: string
          media_bucket?: string | null
          media_path?: string | null
          media_url?: string | null
          position?: number
          post_id?: string
          width?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "post_media_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
        ]
      }
      post_shares: {
        Row: {
          day: string
          post_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          day?: string
          post_id: string
          user_id: string
        }
        Update: {
          day?: string
          post_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "post_shares_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "post_shares_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      post_view_days: {
        Row: {
          day: string
          post_id: string
          views: number
        }
        ComputedFields: never
        Insert: {
          day?: string
          post_id: string
          views?: number
        }
        Update: {
          day?: string
          post_id?: string
          views?: number
        }
        Relationships: [
          {
            foreignKeyName: "post_view_days_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
        ]
      }
      posts: {
        Row: {
          allow_download: boolean
          caption: string
          comment_count: number
          comments_policy: string
          created_at: string
          hashtags: string[]
          id: string
          kind: string
          lang: string | null
          license: string | null
          like_count: number
          media_aspect: number | null
          media_bucket: string
          media_fit: string
          media_path: string | null
          media_url: string | null
          photo_tags: Json
          pinned_at: string | null
          publish_at: string | null
          repost_count: number
          show_on_profile: boolean
          source_url: string | null
          tagged_profile_ids: string[]
          tagged_usernames: string[]
          user_id: string
          view_count: number
          visibility: string
        }
        ComputedFields: never
        Insert: {
          allow_download?: boolean
          caption?: string
          comment_count?: number
          comments_policy?: string
          created_at?: string
          hashtags?: string[]
          id?: string
          kind: string
          lang?: string | null
          license?: string | null
          like_count?: number
          media_aspect?: number | null
          media_bucket?: string
          media_fit?: string
          media_path?: string | null
          media_url?: string | null
          photo_tags?: Json
          pinned_at?: string | null
          publish_at?: string | null
          repost_count?: number
          show_on_profile?: boolean
          source_url?: string | null
          tagged_profile_ids?: string[]
          tagged_usernames?: string[]
          user_id: string
          view_count?: number
          visibility?: string
        }
        Update: {
          allow_download?: boolean
          caption?: string
          comment_count?: number
          comments_policy?: string
          created_at?: string
          hashtags?: string[]
          id?: string
          kind?: string
          lang?: string | null
          license?: string | null
          like_count?: number
          media_aspect?: number | null
          media_bucket?: string
          media_fit?: string
          media_path?: string | null
          media_url?: string | null
          photo_tags?: Json
          pinned_at?: string | null
          publish_at?: string | null
          repost_count?: number
          show_on_profile?: boolean
          source_url?: string | null
          tagged_profile_ids?: string[]
          tagged_usernames?: string[]
          user_id?: string
          view_count?: number
          visibility?: string
        }
        Relationships: [
          {
            foreignKeyName: "posts_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      private_profiles: {
        Row: {
          birth_date: string | null
          hide_presence: boolean
          id: string
          notify_channels: boolean
          notify_comments: boolean
          notify_follows: boolean
          notify_likes: boolean
          notify_live: boolean
          notify_mentions: boolean
          notify_messages: boolean
          sound_invites: boolean
          sound_messages: boolean
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          birth_date?: string | null
          hide_presence?: boolean
          id: string
          notify_channels?: boolean
          notify_comments?: boolean
          notify_follows?: boolean
          notify_likes?: boolean
          notify_live?: boolean
          notify_mentions?: boolean
          notify_messages?: boolean
          sound_invites?: boolean
          sound_messages?: boolean
          updated_at?: string
        }
        Update: {
          birth_date?: string | null
          hide_presence?: boolean
          id?: string
          notify_channels?: boolean
          notify_comments?: boolean
          notify_follows?: boolean
          notify_likes?: boolean
          notify_live?: boolean
          notify_mentions?: boolean
          notify_messages?: boolean
          sound_invites?: boolean
          sound_messages?: boolean
          updated_at?: string
        }
        Relationships: []
      }
      profile_notes: {
        Row: {
          body: string
          expires_at: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          body: string
          expires_at?: string
          updated_at?: string
          user_id?: string
        }
        Update: {
          body?: string
          expires_at?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "profile_notes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      profile_visits: {
        Row: {
          day: string
          profile_id: string
          viewer_id: string
        }
        ComputedFields: never
        Insert: {
          day?: string
          profile_id: string
          viewer_id: string
        }
        Update: {
          day?: string
          profile_id?: string
          viewer_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "profile_visits_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profile_visits_viewer_id_fkey"
            columns: ["viewer_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      profiles: {
        Row: {
          avatar_url: string | null
          banner_url: string | null
          bio: string | null
          city: string | null
          country: string | null
          created_at: string
          display_name: string | null
          first_name: string | null
          id: string
          invisible: boolean
          is_editorial: boolean
          is_private: boolean
          is_verified: boolean
          language: string | null
          last_name: string | null
          learning_languages: string[]
          managed_by: string | null
          profile_music: Json | null
          show_location: boolean
          spoken_languages: string[]
          timezone: string | null
          updated_at: string
          username: string
        }
        ComputedFields: never
        Insert: {
          avatar_url?: string | null
          banner_url?: string | null
          bio?: string | null
          city?: string | null
          country?: string | null
          created_at?: string
          display_name?: string | null
          first_name?: string | null
          id: string
          invisible?: boolean
          is_editorial?: boolean
          is_private?: boolean
          is_verified?: boolean
          language?: string | null
          last_name?: string | null
          learning_languages?: string[]
          managed_by?: string | null
          profile_music?: Json | null
          show_location?: boolean
          spoken_languages?: string[]
          timezone?: string | null
          updated_at?: string
          username: string
        }
        Update: {
          avatar_url?: string | null
          banner_url?: string | null
          bio?: string | null
          city?: string | null
          country?: string | null
          created_at?: string
          display_name?: string | null
          first_name?: string | null
          id?: string
          invisible?: boolean
          is_editorial?: boolean
          is_private?: boolean
          is_verified?: boolean
          language?: string | null
          last_name?: string | null
          learning_languages?: string[]
          managed_by?: string | null
          profile_music?: Json | null
          show_location?: boolean
          spoken_languages?: string[]
          timezone?: string | null
          updated_at?: string
          username?: string
        }
        Relationships: []
      }
      push_tokens: {
        Row: {
          environment: string
          kind: string
          token: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          environment: string
          kind: string
          token: string
          updated_at?: string
          user_id: string
        }
        Update: {
          environment?: string
          kind?: string
          token?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "push_tokens_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      referrals: {
        Row: {
          created_at: string
          referred_id: string
          referrer_id: string
          reviewed_at: string | null
          reviewed_by: string | null
          status: string
          status_reason: string | null
          validated_at: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          referred_id: string
          referrer_id: string
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          status_reason?: string | null
          validated_at?: string | null
        }
        Update: {
          created_at?: string
          referred_id?: string
          referrer_id?: string
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          status_reason?: string | null
          validated_at?: string | null
        }
        Relationships: []
      }
      reports: {
        Row: {
          created_at: string
          id: string
          reason: string
          reporter_id: string
          target_comment_id: string | null
          target_post_id: string | null
          target_user_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          reason: string
          reporter_id: string
          target_comment_id?: string | null
          target_post_id?: string | null
          target_user_id?: string | null
        }
        Update: {
          created_at?: string
          id?: string
          reason?: string
          reporter_id?: string
          target_comment_id?: string | null
          target_post_id?: string | null
          target_user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "reports_reporter_id_fkey"
            columns: ["reporter_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reports_target_comment_id_fkey"
            columns: ["target_comment_id"]
            isOneToOne: false
            referencedRelation: "comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reports_target_post_id_fkey"
            columns: ["target_post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reports_target_user_id_fkey"
            columns: ["target_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      reposts: {
        Row: {
          created_at: string
          post_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          post_id: string
          user_id?: string
        }
        Update: {
          created_at?: string
          post_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "reposts_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reposts_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      saves: {
        Row: {
          created_at: string
          post_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          post_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          post_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "saves_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "saves_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      seasonal_themes: {
        Row: {
          config: NonNullable<Json>
          enabled: boolean
          ends_at: string
          key: string
          starts_at: string
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          config?: NonNullable<Json>
          enabled?: boolean
          ends_at: string
          key: string
          starts_at: string
          title: string
          updated_at?: string
        }
        Update: {
          config?: NonNullable<Json>
          enabled?: boolean
          ends_at?: string
          key?: string
          starts_at?: string
          title?: string
          updated_at?: string
        }
        Relationships: []
      }
      stories: {
        Row: {
          clip_start: number | null
          created_at: string
          duration_seconds: number | null
          photo_display_seconds: number | null
          expires_at: string
          id: string
          kind: string
          media_bucket: string
          media_path: string | null
          media_url: string | null
          music_path: string | null
          music_start: number
          music_title: string | null
          music_url: string | null
          music_volume: number
          original_volume: number
          user_id: string
          visibility: string
        }
        ComputedFields: never
        Insert: {
          clip_start?: number | null
          created_at?: string
          duration_seconds?: number | null
          photo_display_seconds?: number | null
          expires_at?: string
          id?: string
          kind?: string
          media_bucket?: string
          media_path?: string | null
          media_url?: string | null
          music_path?: string | null
          music_start?: number
          music_title?: string | null
          music_url?: string | null
          music_volume?: number
          original_volume?: number
          user_id: string
          visibility?: string
        }
        Update: {
          clip_start?: number | null
          created_at?: string
          duration_seconds?: number | null
          photo_display_seconds?: number | null
          expires_at?: string
          id?: string
          kind?: string
          media_bucket?: string
          media_path?: string | null
          media_url?: string | null
          music_path?: string | null
          music_start?: number
          music_title?: string | null
          music_url?: string | null
          music_volume?: number
          original_volume?: number
          user_id?: string
          visibility?: string
        }
        Relationships: [
          {
            foreignKeyName: "stories_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      story_highlights: {
        Row: {
          cover_url: string | null
          created_at: string
          id: string
          title: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          cover_url?: string | null
          created_at?: string
          id?: string
          title: string
          user_id?: string
        }
        Update: {
          cover_url?: string | null
          created_at?: string
          id?: string
          title?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "story_highlights_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      story_reply_drafts: {
        Row: {
          audio_duration: number | null
          audio_path: string | null
          body: string
          story_id: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          audio_duration?: number | null
          audio_path?: string | null
          body?: string
          story_id: string
          updated_at?: string
          user_id: string
        }
        Update: {
          audio_duration?: number | null
          audio_path?: string | null
          body?: string
          story_id?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "story_reply_drafts_story_id_fkey"
            columns: ["story_id"]
            isOneToOne: false
            referencedRelation: "stories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "story_reply_drafts_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      story_comments: {
        Row: {
          body: string
          created_at: string
          id: string
          media_bucket: string | null
          media_duration: number | null
          media_path: string | null
          story_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          body: string
          created_at?: string
          id?: string
          media_bucket?: string | null
          media_duration?: number | null
          media_path?: string | null
          story_id: string
          user_id: string
        }
        Update: {
          body?: string
          created_at?: string
          id?: string
          media_bucket?: string | null
          media_duration?: number | null
          media_path?: string | null
          story_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "story_comments_story_id_fkey"
            columns: ["story_id"]
            isOneToOne: false
            referencedRelation: "stories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "story_comments_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      story_replies: {
        Row: {
          body: string
          created_at: string
          id: string
          story_id: string
          story_owner_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          body: string
          created_at?: string
          id?: string
          story_id: string
          story_owner_id?: string
          user_id: string
        }
        Update: {
          body?: string
          created_at?: string
          id?: string
          story_id?: string
          story_owner_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "story_replies_story_id_fkey"
            columns: ["story_id"]
            isOneToOne: false
            referencedRelation: "stories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "story_replies_story_owner_id_fkey"
            columns: ["story_owner_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "story_replies_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      story_reactions: {
        Row: {
          created_at: string
          emoji: string
          story_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          emoji: string
          story_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          emoji?: string
          story_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "story_reactions_story_id_fkey"
            columns: ["story_id"]
            isOneToOne: false
            referencedRelation: "stories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "story_reactions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      user_comment_filters: {
        Row: {
          created_at: string
          phrase: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          phrase: string
          user_id?: string
        }
        Update: {
          created_at?: string
          phrase?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "user_comment_filters_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      user_presence: {
        Row: {
          last_seen: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          last_seen?: string
          user_id: string
        }
        Update: {
          last_seen?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "user_presence_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      user_sounds: {
        Row: {
          created_at: string
          duration: number | null
          id: string
          path: string
          source: string
          title: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          duration?: number | null
          id?: string
          path: string
          source?: string
          title: string
          user_id?: string
        }
        Update: {
          created_at?: string
          duration?: number | null
          id?: string
          path?: string
          source?: string
          title?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "user_sounds_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      user_suspensions: {
        Row: {
          created_at: string
          id: string
          lifted_at: string | null
          lifted_by: string | null
          reason: string | null
          suspended_by: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          lifted_at?: string | null
          lifted_by?: string | null
          reason?: string | null
          suspended_by: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          lifted_at?: string | null
          lifted_by?: string | null
          reason?: string | null
          suspended_by?: string
          user_id?: string
        }
        Relationships: []
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      acting_uid: { Args: Record<PropertyKey, never>; Returns: string }
      admin_reschedule_post: {
        Args: { p_post: string; p_publish_at: string }
        Returns: undefined
      }
      admin_review_certification: {
        Args: { p_action: string; p_id: string }
        Returns: undefined
      }
      admin_suspend_user: {
        Args: { p_reason?: string; p_user: string }
        Returns: undefined
      }
      admin_unsuspend_user: { Args: { p_user: string }; Returns: undefined }
      are_friends: { Args: { a: string; b: string }; Returns: boolean }
      assert_owner: { Args: Record<PropertyKey, never>; Returns: undefined }
      assign_personal_founder: { Args: { p_user: string }; Returns: number }
      badge_of: { Args: { p_user: string }; Returns: Json }
      c4_run: {
        Args: {
          b: number[]
          c: number
          dc: number
          dr: number
          mark: number
          r: number
        }
        Returns: number
      }
      can_invite_to_game: {
        Args: { me: string; other: string }
        Returns: boolean
      }
      can_view_content: {
        Args: { owner: string; vis: string }
        Returns: boolean
      }
      cancel_certification_request: {
        Args: { p_id: string }
        Returns: undefined
      }
      channel_owner_of: { Args: { p_channel: string }; Returns: string }
      claim_founder: { Args: { p_token: string }; Returns: Json }
      claim_game_timeout: {
        Args: { target: string }
        Returns: {
          created_at: string
          end_reason: string | null
          game: string
          guest_id: string
          host_id: string
          id: string
          last_move_at: string
          move_count: number
          state: NonNullable<Json>
          status: string
          turn_id: string | null
          winner_id: string | null
        }
        SetofOptions: {
          from: "*"
          to: "game_matches"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      claim_owner: { Args: Record<PropertyKey, never>; Returns: Json }
      close_call: {
        Args: {
          c: Omit<
            Database["public"]["Tables"]["calls"]["Row"],
            Database["public"]["Tables"]["calls"]["ComputedFields"]
          >
          new_status: string
        }
        Returns: {
          answered_at: string | null
          callee_id: string
          caller_id: string
          conversation_id: string
          created_at: string
          ended_at: string | null
          heartbeat_at: string
          id: string
          kind: string
          status: string
        }
        SetofOptions: {
          from: "*"
          to: "calls"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      create_editorial_profile: {
        Args: {
          p_avatar?: string
          p_bio: string
          p_display: string
          p_username: string
        }
        Returns: string
      }
      create_founder_invitation: { Args: { p_note?: string }; Returns: string }
      create_game_invite: {
        Args: { game_kind: string; guest: string }
        Returns: {
          created_at: string
          end_reason: string | null
          game: string
          guest_id: string
          host_id: string
          id: string
          last_move_at: string
          move_count: number
          state: NonNullable<Json>
          status: string
          turn_id: string | null
          winner_id: string | null
        }
        SetofOptions: {
          from: "*"
          to: "game_matches"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      create_group_conversation: {
        Args: { p_member_ids: string[]; p_title: string }
        Returns: string
      }
      delete_my_rejected_certifications: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      end_live: {
        Args: { p_live: string }
        Returns: {
          comments_enabled: boolean
          created_at: string
          ended_at: string | null
          host_id: string
          id: string
          kind: string
          max_viewers: number
          started_at: string
          status: string
          title: string
        }
        SetofOptions: {
          from: "*"
          to: "lives"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      expire_game_invites: { Args: { who: string }; Returns: undefined }
      expire_stale_calls: { Args: { who: string }; Returns: undefined }
      founder_overview: { Args: Record<PropertyKey, never>; Returns: Json }
      founders_count: { Args: Record<PropertyKey, never>; Returns: number }
      game_board: { Args: { s: Json }; Returns: number[] }
      game_label: { Args: { g: string }; Returns: string }
      get_or_create_direct_conversation: {
        Args: { other: string }
        Returns: string
      }
      invite_collaborator: {
        Args: { p_post: string; p_user: string }
        Returns: undefined
      }
      is_accepted_collaborator: {
        Args: { p_post: string; p_user: string }
        Returns: boolean
      }
      is_blocked_between: { Args: { a: string; b: string }; Returns: boolean }
      is_channel_admin_or_owner: {
        Args: { p_channel: string; p_user: string }
        Returns: boolean
      }
      is_channel_member: {
        Args: { p_channel: string; p_user: string }
        Returns: boolean
      }
      is_conversation_member: { Args: { conv: string }; Returns: boolean }
      is_owner: { Args: { uid?: string }; Returns: boolean }
      is_post_author: {
        Args: { p_post: string; p_user: string }
        Returns: boolean
      }
      is_room_member: { Args: { room: string; who: string }; Returns: boolean }
      is_suspended: { Args: { uid?: string }; Returns: boolean }
      join_live: {
        Args: { p_live: string }
        Returns: {
          comments_enabled: boolean
          created_at: string
          ended_at: string | null
          host_id: string
          id: string
          kind: string
          max_viewers: number
          started_at: string
          status: string
          title: string
        }
        SetofOptions: {
          from: "*"
          to: "lives"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      leave_game: {
        Args: { target: string }
        Returns: {
          created_at: string
          end_reason: string | null
          game: string
          guest_id: string
          host_id: string
          id: string
          last_move_at: string
          move_count: number
          state: NonNullable<Json>
          status: string
          turn_id: string | null
          winner_id: string | null
        }
        SetofOptions: {
          from: "*"
          to: "game_matches"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      leave_live: { Args: { p_live: string }; Returns: undefined }
      moderate_live: {
        Args: { p_action: string; p_live: string; p_user: string }
        Returns: undefined
      }
      my_identities: {
        Args: Record<PropertyKey, never>
        Returns: {
          avatar_url: string
          display_name: string
          id: string
          is_editorial: boolean
          unread: number
          username: string
        }[]
      }
      my_memories: {
        Args: Record<PropertyKey, never>
        Returns: {
          allow_download: boolean
          caption: string
          comment_count: number
          comments_policy: string
          created_at: string
          hashtags: string[]
          id: string
          kind: string
          lang: string | null
          license: string | null
          like_count: number
          media_aspect: number | null
          media_bucket: string
          media_fit: string
          media_path: string | null
          media_url: string | null
          pinned_at: string | null
          publish_at: string | null
          repost_count: number
          show_on_profile: boolean
          source_url: string | null
          tagged_usernames: string[]
          user_id: string
          view_count: number
          visibility: string
        }[]
        SetofOptions: {
          from: "*"
          to: "posts"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      nova_coin_balance: { Args: Record<PropertyKey, never>; Returns: number }
      online_among: { Args: { ids: string[] }; Returns: string[] }
      owner_audit_log: {
        Args: Record<PropertyKey, never>
        Returns: {
          action: string
          created_at: string
          id: string
          ip_address: string
        }[]
      }
      owner_certification_requests: {
        Args: Record<PropertyKey, never>
        Returns: {
          adult_confirmed: boolean
          created_at: string
          display_name: string
          has_document: boolean
          id: string
          reviewed_at: string
          reviewed_by: string
          status: string
          user_id: string
          username: string
        }[]
      }
      owner_founder_invitations: {
        Args: Record<PropertyKey, never>
        Returns: {
          created_at: string
          expires_at: string
          id: string
          note: string
          revoked_at: string
          used_at: string
          used_by: string
        }[]
      }
      owner_founders: {
        Args: Record<PropertyKey, never>
        Returns: {
          avatar_url: string
          display_name: string
          founder_number: number
          granted_at: string
          role: string
          user_id: string
          username: string
        }[]
      }
      owner_network_stats: { Args: { p_days?: number }; Returns: Json }
      owner_overview: { Args: Record<PropertyKey, never>; Returns: Json }
      owner_recent_reports: {
        Args: { p_limit?: number }
        Returns: {
          created_at: string
          id: string
          reason: string
          reporter_display_name: string
          reporter_id: string
          reporter_username: string
          target_comment_id: string
          target_post_id: string
          target_user_id: string
          target_username: string
        }[]
      }
      owner_revoke_session: { Args: { p_id: string }; Returns: undefined }
      owner_scheduled_posts: {
        Args: { p_profile?: string }
        Returns: {
          caption: string
          created_at: string
          display_name: string
          id: string
          kind: string
          publish_at: string
          user_id: string
          username: string
        }[]
      }
      owner_search_users: {
        Args: { p_offset?: number; p_query?: string }
        Returns: {
          app_role: string
          avatar_url: string
          created_at: string
          display_name: string
          founder_number: number
          id: string
          is_editorial: boolean
          is_verified: boolean
          posts_count: number
          reports_count: number
          suspended: boolean
          username: string
        }[]
      }
      owner_sessions: {
        Args: Record<PropertyKey, never>
        Returns: {
          aal: string
          created_at: string
          id: string
          ip: string
          updated_at: string
          user_agent: string
        }[]
      }
      owner_user_detail: {
        Args: { p_user: string }
        Returns: {
          app_role: string
          avatar_url: string
          created_at: string
          display_name: string
          founder_number: number
          id: string
          is_editorial: boolean
          is_verified: boolean
          posts_count: number
          reports_count: number
          suspended: boolean
          suspension_reason: string
          username: string
        }[]
      }
      play_game_move: {
        Args: { move: Json; target: string }
        Returns: {
          created_at: string
          end_reason: string | null
          game: string
          guest_id: string
          host_id: string
          id: string
          last_move_at: string
          move_count: number
          state: NonNullable<Json>
          status: string
          turn_id: string | null
          winner_id: string | null
        }
        SetofOptions: {
          from: "*"
          to: "game_matches"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      presence_ping: { Args: { online: boolean }; Returns: undefined }
      profile_stats: {
        Args: { p_days?: number; p_profile: string }
        Returns: Json
      }
      record_solo_game_history: {
        Args: { p_detail?: Json; p_game: string; p_score: number; p_source_id: string }
        Returns: string
      }
      record_post_share: { Args: { p_post: string }; Returns: undefined }
      record_post_view: { Args: { target: string }; Returns: undefined }
      record_profile_visit: { Args: { p_profile: string }; Returns: undefined }
      referral_stats: { Args: Record<PropertyKey, never>; Returns: Json }
      register_push_token: {
        Args: { env: string; push_token: string; token_kind: string }
        Returns: undefined
      }
      register_referral: { Args: { p_referrer: string }; Returns: undefined }
      register_referral_by_username: {
        Args: { p_username: string }
        Returns: Json
      }
      request_certification: {
        Args: { p_adult: boolean }
        Returns: {
          adult_confirmed: boolean
          created_at: string
          document_path: string | null
          id: string
          reviewed_at: string | null
          reviewed_by: string | null
          status: string
          user_id: string
        }
        SetofOptions: {
          from: "*"
          to: "certification_requests"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      respond_collaborator: {
        Args: { p_accept: boolean; p_post: string }
        Returns: undefined
      }
      respond_game_invite: {
        Args: { accept: boolean; target: string }
        Returns: {
          created_at: string
          end_reason: string | null
          game: string
          guest_id: string
          host_id: string
          id: string
          last_move_at: string
          move_count: number
          state: NonNullable<Json>
          status: string
          turn_id: string | null
          winner_id: string | null
        }
        SetofOptions: {
          from: "*"
          to: "game_matches"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      review_birth_date_correction: {
        Args: { p_approve: boolean; p_id: string }
        Returns: undefined
      }
      revoke_founder_invitation: { Args: { p_id: string }; Returns: undefined }
      send_score_challenge: {
        Args: { friend: string; game_kind: string; score: number }
        Returns: undefined
      }
      set_feature_flag: {
        Args: { p_enabled: boolean; p_key: string }
        Returns: undefined
      }
      set_referral_status: {
        Args: { p_reason?: string; p_referred: string; p_status: string }
        Returns: undefined
      }
      set_seasonal_theme: {
        Args: {
          p_enabled: boolean
          p_ends: string
          p_key: string
          p_starts: string
        }
        Returns: undefined
      }
      start_call: {
        Args: { call_kind: string; callee: string }
        Returns: {
          answered_at: string | null
          callee_id: string
          caller_id: string
          conversation_id: string
          created_at: string
          ended_at: string | null
          heartbeat_at: string
          id: string
          kind: string
          status: string
        }
        SetofOptions: {
          from: "*"
          to: "calls"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      start_live: {
        Args: { p_cohost_ids: string[]; p_kind: string; p_title: string }
        Returns: {
          comments_enabled: boolean
          created_at: string
          ended_at: string | null
          host_id: string
          id: string
          kind: string
          max_viewers: number
          started_at: string
          status: string
          title: string
        }
        SetofOptions: {
          from: "*"
          to: "lives"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      submit_game_score: {
        Args: { game_kind: string; score: number }
        Returns: number
      }
      trending_hashtags: {
        Args: { p_hours?: number }
        Returns: {
          distinct_users: number
          hashtag: string
          interactions: number
          score: number
        }[]
      }
      try_uuid: { Args: { t: string }; Returns: string }
      typing_allowed: { Args: { conv: string }; Returns: boolean }
      update_call: {
        Args: { action: string; target_call: string }
        Returns: {
          answered_at: string | null
          callee_id: string
          caller_id: string
          conversation_id: string
          created_at: string
          ended_at: string | null
          heartbeat_at: string
          id: string
          kind: string
          status: string
        }
        SetofOptions: {
          from: "*"
          to: "calls"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      username_available: { Args: { candidate: string }; Returns: boolean }
    }
    Enums: {
      [_ in never]: never
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {},
  },
} as const
