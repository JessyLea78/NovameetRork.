// Sends Apple push notifications for NovaMeet:
//  - { call_id }          -> VoIP push (PushKit / CallKit) to the callee of a ringing call started by the caller.
//  - { conversation_id }  -> alert push to the other members after the caller just sent a message there.
//  - { match_id }         -> alert push to the guest of a NovaGames invite the caller just created.
//  - { room_id }          -> alert push to the players invited to a NovaGames room the caller hosts.
//  - { founder_invitation_id } -> alert the exact recipient or OWNER about a persisted founder-invitation lifecycle notification.
//  - { live_invitation_id } -> alert the invitee for a still-pending, persisted LIVE invitation.
//  - { live_cohost_live_id } -> alert invited cohosts created before the first frame is broadcast.
// Custom sounds (nova_message.caf / nova_invite.caf, bundled in the app) follow each recipient's
// sound preferences; when a sound is turned off the alert is silent.
// Inert (returns configured:false) until the APNs secrets are set:
//   APNS_KEY_P8 (contents of the .p8 file), APNS_KEY_ID, APNS_TEAM_ID, APNS_TOPIC (bundle id).
import { requireAuth, createAdminClient, AuthError, corsHeaders } from "../_shared/auth.ts";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

type Token = { token: string; kind: string; environment: string; user_id: string };
type ProfileRow = { id: string; display_name: string | null; first_name: string | null; last_name: string | null; username: string };

const displayName = (p: ProfileRow | null | undefined) => {
  if (!p) return "NovaMeet";
  const full = [p.first_name, p.last_name].filter(Boolean).join(" ").trim();
  return (p.display_name?.trim() || full || p.username || "NovaMeet").slice(0, 60);
};

// ---- APNs auth token (ES256 JWT, reused for up to 50 minutes) ----
let cachedJwt: { token: string; at: number } | null = null;

const b64url = (data: ArrayBuffer | Uint8Array | string) => {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

async function apnsJwt(p8: string, keyId: string, teamId: string) {
  const now = Math.floor(Date.now() / 1000);
  if (cachedJwt && now - cachedJwt.at < 50 * 60) return cachedJwt.token;
  const pem = p8.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const header = b64url(JSON.stringify({ alg: "ES256", kid: keyId }));
  const claims = b64url(JSON.stringify({ iss: teamId, iat: now }));
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(`${header}.${claims}`));
  const token = `${header}.${claims}.${b64url(sig)}`;
  cachedJwt = { token, at: now };
  return token;
}

async function send(t: Token, payload: unknown, opts: { jwt: string; topic: string; voip: boolean; collapse?: string }) {
  const host = t.environment === "production" ? "https://api.push.apple.com" : "https://api.sandbox.push.apple.com";
  const headers: Record<string, string> = {
    authorization: `bearer ${opts.jwt}`,
    "apns-topic": opts.voip ? `${opts.topic}.voip` : opts.topic,
    "apns-push-type": opts.voip ? "voip" : "alert",
    "apns-priority": "10",
    "apns-expiration": opts.voip ? "0" : String(Math.floor(Date.now() / 1000) + 86400),
    "content-type": "application/json",
  };
  if (opts.collapse) headers["apns-collapse-id"] = opts.collapse.slice(0, 64);
  const res = await fetch(`${host}/3/device/${t.token}`, { method: "POST", headers, body: JSON.stringify(payload) });
  let reason = "";
  if (res.status !== 200) {
    try { reason = (await res.json()).reason ?? ""; } catch { /* empty body */ }
  } else {
    await res.body?.cancel();
  }
  return { status: res.status, reason };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const { user } = await requireAuth(req);
    const body = await req.json().catch(() => ({}));
    const callId = typeof body.call_id === "string" && UUID.test(body.call_id) ? body.call_id : null;
    const conversationId = typeof body.conversation_id === "string" && UUID.test(body.conversation_id) ? body.conversation_id : null;
    const matchId = typeof body.match_id === "string" && UUID.test(body.match_id) ? body.match_id : null;
    const roomId = typeof body.room_id === "string" && UUID.test(body.room_id) ? body.room_id : null;
    const founderInvitationId = typeof body.founder_invitation_id === "string" && UUID.test(body.founder_invitation_id)
      ? body.founder_invitation_id : null;
    const liveInvitationId = typeof body.live_invitation_id === "string" && UUID.test(body.live_invitation_id)
      ? body.live_invitation_id : null;
    const liveCohostId = typeof body.live_cohost_live_id === "string" && UUID.test(body.live_cohost_live_id)
      ? body.live_cohost_live_id : null;
    if (!callId && !conversationId && !matchId && !roomId && !founderInvitationId && !liveInvitationId && !liveCohostId) {
      return json({ error: "call_id, conversation_id, match_id, room_id, founder_invitation_id or LIVE invitation id required" }, 400);
    }

    const p8 = Deno.env.get("APNS_KEY_P8") ?? "";
    const keyId = Deno.env.get("APNS_KEY_ID") ?? "";
    const teamId = Deno.env.get("APNS_TEAM_ID") ?? "";
    const topic = Deno.env.get("APNS_TOPIC") ?? "";
    if (!p8 || !keyId || !teamId || !topic) return json({ configured: false, sent: 0 });

    const admin = createAdminClient();
    const { data: me } = await admin.from("profiles")
      .select("id, display_name, first_name, last_name, username").eq("id", user.id).maybeSingle<ProfileRow>();
    const senderName = displayName(me);

    let recipients: string[] = [];
    let voip = false;
    let payload: Record<string, unknown> = {};
    // Destination explicite du tap (l'app ne doit jamais deviner par présence d'id) :
    // `type` + identifiant de la notification in-app correspondante, résolus par destinataire.
    let pushType = "";
    let notifQuery: { kind: string; column: string; value: string } | null = null;
    let collapse: string | undefined;
    // Per-recipient sound (null = silent alert).
    let soundFor: (userId: string) => string | null = () => null;

    if (founderInvitationId) {
      const { data: invitation } = await admin.from("founder_invitations")
        .select("id, created_by, invited_user_id, used_at, refused_at, revoked_at, expires_at")
        .eq("id", founderInvitationId).maybeSingle();
      if (!invitation || !invitation.invited_user_id || invitation.revoked_at
          || new Date(invitation.expires_at).getTime() <= Date.now()) {
        return json({ configured: true, sent: 0 });
      }

      const pending = !invitation.used_at && !invitation.refused_at;
      const accepted = !!invitation.used_at;
      const expectedSender = pending ? invitation.created_by : invitation.invited_user_id;
      const target = pending ? invitation.invited_user_id : invitation.created_by;
      const kind = pending ? "founder_invitation" : accepted ? "founder_accepted" : "founder_refused";
      if (user.id !== expectedSender || !target) return json({ error: "Forbidden" }, 403);

      const { data: notification } = await admin.from("notifications").select("id")
        .eq("user_id", target).eq("kind", kind)
        .eq("founder_invitation_id", founderInvitationId)
        .eq("read", false).order("created_at", { ascending: false }).limit(1).maybeSingle();
      if (!notification) return json({ configured: true, sent: 0 });

      const { data: pref } = await admin.from("private_profiles")
        .select("sound_invites").eq("id", target).maybeSingle();
      recipients = [target];
      pushType = kind;
      notifQuery = { kind, column: "founder_invitation_id", value: founderInvitationId };
      const title = pending ? "Invitation fondateur NovaMeet" : "Invitation fondateur NovaMeet";
      const text = pending
        ? `${senderName} vous a envoyé une invitation fondateur. Ouvrez NovaMeet pour répondre.`
        : accepted
          ? "Votre invitation fondateur a été acceptée."
          : "Votre invitation fondateur a été refusée.";
      payload = { aps: { alert: { title, body: text } }, founder_invitation_id: founderInvitationId };
      soundFor = () => (pref?.sound_invites === false ? null : "nova_invite.caf");
      collapse = `founder-${founderInvitationId}`;
    } else if (liveCohostId) {
      const { data: live } = await admin.from("lives")
        .select("id,host_id,title,status").eq("id", liveCohostId).maybeSingle();
      if (!live || live.host_id !== user.id || live.status !== "live") return json({ configured: true, sent: 0 });
      const { data: invited } = await admin.from("live_participants").select("user_id")
        .eq("live_id", liveCohostId).eq("role", "cohost").eq("status", "invited");
      const ids = (invited ?? []).map((p: { user_id: string }) => p.user_id);
      if (ids.length === 0) return json({ configured: true, sent: 0 });
      const { data: blocks } = await admin.from("blocks").select("blocker_id,blocked_id")
        .or(`and(blocker_id.eq.${user.id},blocked_id.in.(${ids.join(",")})),and(blocked_id.eq.${user.id},blocker_id.in.(${ids.join(",")}))`);
      const blocked = new Set((blocks ?? []).flatMap((b: { blocker_id: string; blocked_id: string }) => [b.blocker_id, b.blocked_id]));
      type LiveInvitePref = { id: string; notify_live: boolean | null; sound_invites: boolean | null };
      const { data: prefs } = await admin.from("private_profiles").select("id,notify_live,sound_invites").in("id", ids);
      const prefById = new Map<string, LiveInvitePref>(
        (prefs ?? []).map((p: LiveInvitePref) => [p.id, p] as [string, LiveInvitePref]),
      );
      const { data: notifications } = await admin.from("notifications").select("user_id")
        .in("user_id", ids).eq("actor_id", user.id).eq("kind", "live_cohost")
        .eq("live_id", liveCohostId).eq("read", false);
      const notified = new Set((notifications ?? []).map((n: { user_id: string }) => n.user_id));
      recipients = ids.filter((id) => !blocked.has(id) && prefById.get(id)?.notify_live !== false && notified.has(id));
      if (recipients.length === 0) return json({ configured: true, sent: 0 });
      pushType = "live_cohost";
      notifQuery = { kind: "live_cohost", column: "live_id", value: liveCohostId };
      payload = {
        aps: { alert: { title: "Invitation à co-animer", body: `${senderName} vous invite comme co-animateur : ${String(live.title ?? "").slice(0, 70)}` } },
        live_id: liveCohostId,
      };
      soundFor = (id) => (prefById.get(id)?.sound_invites === false ? null : "nova_invite.caf");
      collapse = `live-cohost-${liveCohostId}`;
    } else if (liveInvitationId) {
      // Only the authenticated inviter may request a push for a pending invitation.
      // Acceptance/refusal is handled in-app by respond_live_invitation, never by APNs.
      const { data: invitation } = await admin.from("live_invitations")
        .select("id,live_id,inviter_id,invitee_id,role,status,expires_at")
        .eq("id", liveInvitationId).maybeSingle();
      if (!invitation || invitation.inviter_id !== user.id || invitation.status !== "pending"
          || new Date(invitation.expires_at).getTime() <= Date.now()) {
        return json({ configured: true, sent: 0 });
      }
      const { data: live } = await admin.from("lives")
        .select("id,title,host_id,status").eq("id", invitation.live_id).maybeSingle();
      if (!live || live.status !== "live") return json({ configured: true, sent: 0 });
      const { data: blocked } = await admin.from("blocks").select("blocker_id")
        .or(`and(blocker_id.eq.${user.id},blocked_id.eq.${invitation.invitee_id}),and(blocker_id.eq.${invitation.invitee_id},blocked_id.eq.${user.id})`);
      if (blocked?.length) return json({ configured: true, sent: 0 });
      const { data: notification } = await admin.from("notifications").select("id")
        .eq("user_id", invitation.invitee_id).eq("actor_id", user.id)
        .eq("kind", "live_invite").eq("live_id", invitation.live_id)
        .eq("read", false).order("created_at", { ascending: false }).limit(1).maybeSingle();
      if (!notification) return json({ configured: true, sent: 0 });
      const { data: pref } = await admin.from("private_profiles")
        .select("notify_live,sound_invites").eq("id", invitation.invitee_id).maybeSingle();
      if (pref?.notify_live === false) return json({ configured: true, sent: 0 });

      recipients = [invitation.invitee_id];
      pushType = "live_invite";
      notifQuery = { kind: "live_invite", column: "live_id", value: invitation.live_id };
      const invitationKind = invitation.role === "cohost" ? "co-animateur" : "commentateur";
      payload = {
        aps: { alert: { title: "Invitation LIVE NovaMeet", body: `${senderName} vous invite comme ${invitationKind} : ${String(live.title ?? "").slice(0, 70)}. Ouvrez NovaMeet pour répondre.` } },
        live_id: invitation.live_id,
      };
      soundFor = () => (pref?.sound_invites === false ? null : "nova_invite.caf");
      collapse = `live-${live.id}-${invitation.invitee_id}`;
    } else if (roomId) {
      // Only the host of a lobby that is still open may notify the players who have not answered yet.
      const { data: room } = await admin.from("game_rooms")
        .select("id, game, host_id, status, created_at").eq("id", roomId).maybeSingle();
      if (!room || room.host_id !== user.id || room.status !== "lobby") return json({ configured: true, sent: 0 });
      if (Date.now() - new Date(room.created_at).getTime() > 10 * 60_000) return json({ configured: true, sent: 0 });
      const { data: invited } = await admin.from("game_room_players").select("user_id").eq("room_id", roomId).eq("status", "invited");
      const ids = (invited ?? []).map((p: { user_id: string }) => p.user_id);
      if (ids.length === 0) return json({ configured: true, sent: 0 });
      const { data: blocks } = await admin.from("blocks").select("blocker_id, blocked_id")
        .or(`and(blocker_id.eq.${user.id},blocked_id.in.(${ids.join(",")})),and(blocked_id.eq.${user.id},blocker_id.in.(${ids.join(",")}))`);
      const blocked = new Set((blocks ?? []).flatMap((b: { blocker_id: string; blocked_id: string }) => [b.blocker_id, b.blocked_id]));
      const { data: prefs } = await admin.from("private_profiles").select("id, sound_invites").in("id", ids);
      const silent = new Set((prefs ?? []).filter((p: { sound_invites: boolean }) => p.sound_invites === false).map((p: { id: string }) => p.id));
      const label: Record<string, string> = {
        ludo: "Ludo", snakes_ladders: "Serpents & Échelles", checkers: "Dames", memory: "Memory", quiz: "Quiz", snake: "Snake arena", "2048": "2048",
      };
      recipients = ids.filter((id) => !blocked.has(id));
      pushType = "room";
      notifQuery = { kind: "invite", column: "room_id", value: room.id };
      payload = {
        aps: { alert: { title: "NovaGames", body: `${senderName} vous invite à une partie de ${label[room.game] ?? "jeu"}` } },
        room_id: room.id,
      };
      soundFor = (id) => (silent.has(id) ? null : "nova_invite.caf");
      collapse = `room-${room.id}`;
    } else if (matchId) {
      // Only the host of an invite that is still pending may notify the guest.
      const { data: match } = await admin.from("game_matches")
        .select("id, game, host_id, guest_id, status, created_at").eq("id", matchId).maybeSingle();
      if (!match || match.host_id !== user.id || match.status !== "invited") return json({ configured: true, sent: 0 });
      if (Date.now() - new Date(match.created_at).getTime() > 10 * 60_000) return json({ configured: true, sent: 0 });
      const { data: blocks } = await admin.from("blocks").select("blocker_id")
        .or(`and(blocker_id.eq.${user.id},blocked_id.eq.${match.guest_id}),and(blocker_id.eq.${match.guest_id},blocked_id.eq.${user.id})`);
      if (blocks && blocks.length) return json({ configured: true, sent: 0 });
      const { data: pref } = await admin.from("private_profiles").select("sound_invites").eq("id", match.guest_id).maybeSingle();
      const label: Record<string, string> = { tictactoe: "Morpion", connect4: "Puissance 4", rps: "Pierre-Feuille-Ciseaux" };
      recipients = [match.guest_id];
      pushType = "match";
      notifQuery = { kind: "invite", column: "match_id", value: match.id };
      payload = {
        aps: { alert: { title: "NovaGames", body: `${senderName} vous invite à une partie de ${label[match.game] ?? "jeu"}` } },
        match_id: match.id,
      };
      soundFor = () => (pref?.sound_invites === false ? null : "nova_invite.caf");
      collapse = `game-${match.id}`;
    } else if (callId) {
      // Only the caller of a call that is still ringing may ring the callee.
      const { data: call } = await admin.from("calls")
        .select("id, caller_id, callee_id, kind, status, conversation_id").eq("id", callId).maybeSingle();
      if (!call || call.caller_id !== user.id || call.status !== "ringing") return json({ configured: true, sent: 0 });
      recipients = [call.callee_id];
      pushType = "call";
      voip = true;
      payload = { call_id: call.id, caller_name: senderName, video: call.kind === "video", conversation_id: call.conversation_id };
    } else {
      // The caller must be a member and must have just sent a message there (no free-form pushes).
      const { data: membership } = await admin.from("conversation_members")
        .select("user_id").eq("conversation_id", conversationId).eq("user_id", user.id).maybeSingle();
      if (!membership) return json({ error: "Forbidden" }, 403);
      const since = new Date(Date.now() - 60_000).toISOString();
      const { data: msg } = await admin.from("messages")
        .select("id, body, media_kind, created_at").eq("conversation_id", conversationId).eq("sender_id", user.id)
        .gte("created_at", since).order("created_at", { ascending: false }).limit(1).maybeSingle();
      if (!msg) return json({ configured: true, sent: 0 });

      const { data: members } = await admin.from("conversation_members")
        .select("user_id").eq("conversation_id", conversationId).neq("user_id", user.id);
      const others = (members ?? []).map((m: { user_id: string }) => m.user_id);
      if (others.length === 0) return json({ configured: true, sent: 0 });

      // Respect blocks in both directions and the "messages" notification preference.
      const { data: blocks } = await admin.from("blocks").select("blocker_id, blocked_id")
        .or(`and(blocker_id.eq.${user.id},blocked_id.in.(${others.join(",")})),and(blocked_id.eq.${user.id},blocker_id.in.(${others.join(",")}))`);
      const blocked = new Set((blocks ?? []).flatMap((b: { blocker_id: string; blocked_id: string }) => [b.blocker_id, b.blocked_id]));
      const { data: prefs } = await admin.from("private_profiles").select("id, notify_messages, sound_messages").in("id", others);
      const muted = new Set((prefs ?? []).filter((p: { notify_messages: boolean }) => !p.notify_messages).map((p: { id: string }) => p.id));
      const silent = new Set((prefs ?? []).filter((p: { sound_messages: boolean }) => p.sound_messages === false).map((p: { id: string }) => p.id));
      recipients = others.filter((id) => !blocked.has(id) && !muted.has(id));
      soundFor = (id) => (silent.has(id) ? null : "nova_message.caf");

      const text = msg.media_kind === "photo" && (msg.body === "" || msg.body.startsWith("📷")) ? "📷 Photo" : String(msg.body);
      pushType = "message";
      notifQuery = { kind: "message", column: "conversation_id", value: conversationId };
      payload = {
        aps: {
          alert: { title: senderName, body: text.length > 140 ? text.slice(0, 137) + "…" : text },
          "thread-id": conversationId,
        },
        conversation_id: conversationId,
        sender_id: user.id,
      };
      collapse = msg.id;
    }

    if (recipients.length === 0) return json({ configured: true, sent: 0 });
    const { data: tokens } = await admin.from("push_tokens")
      .select("token, kind, environment, user_id").in("user_id", recipients).eq("kind", voip ? "voip" : "apns");
    if (!tokens || tokens.length === 0) return json({ configured: true, sent: 0 });

    const jwt = await apnsJwt(p8, keyId, teamId);
    let sent = 0;
    const stale: string[] = [];
    // Notification in-app de ce destinataire (pour la marquer lue au tap) : best-effort,
    // la plus récente de ce type visant ce contenu ; absente = l'app retombe sur le couple type+ids.
    const notifIdFor = new Map<string, string | null>();
    const resolveNotifId = async (userId: string): Promise<string | null> => {
      if (notifIdFor.has(userId)) return notifIdFor.get(userId) ?? null;
      let nid: string | null = null;
      if (notifQuery) {
        const { data } = await admin.from("notifications").select("id")
          .eq("user_id", userId).eq("kind", notifQuery.kind).eq(notifQuery.column, notifQuery.value)
          .eq("read", false).order("created_at", { ascending: false }).limit(1).maybeSingle();
        nid = (data as { id: string } | null)?.id ?? null;
      }
      notifIdFor.set(userId, nid);
      return nid;
    };
    await Promise.all((tokens as Token[]).map(async (t) => {
      try {
        const nid = await resolveNotifId(t.user_id);
        const base: Record<string, unknown> = {
          ...payload, type: pushType, recipient_id: t.user_id,
          ...(nid ? { notification_id: nid } : {}),
        };
        let p: unknown = base;
        if (!voip && payload.aps) {
          const sound = soundFor(t.user_id);
          p = { ...base, aps: { ...(payload.aps as Record<string, unknown>), ...(sound ? { sound } : {}) } };
        }
        const r = await send(t, p, { jwt, topic, voip, collapse });
        if (r.status === 200) sent++;
        else if (r.status === 410 || r.reason === "BadDeviceToken" || r.reason === "Unregistered" || r.reason === "DeviceTokenNotForTopic") stale.push(t.token);
        else console.error("apns rejected", r.status, r.reason);
      } catch (e) {
        console.error("apns send failed", e);
      }
    }));
    if (stale.length) await admin.from("push_tokens").delete().in("token", stale);
    return json({ configured: true, sent });
  } catch (err) {
    if (err instanceof AuthError) return json({ error: "Unauthorized" }, 401);
    console.error("push failed", err);
    return json({ error: "push failed" }, 500);
  }
});
