// Public preview of a shared NovaMeet post, used by the web page behind https://<site>/p/?id=<post id>
// when the app is not installed. It never widens access:
// - only PUBLIC posts of NON-PRIVATE accounts return content (author, caption, photo);
// - friends-only / private posts return { status: "restricted" } without author or content;
// - deleted posts, posts of deleted accounts or unknown ids return { status: "unavailable" }.
import { createAdminClient, corsHeaders } from "../_shared/auth.ts";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json", "Cache-Control": "public, max-age=60" },
  });

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "GET" && req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  let id = new URL(req.url).searchParams.get("id") ?? "";
  if (!id && req.method === "POST") {
    try { id = String((await req.json())?.id ?? ""); } catch { /* ignore */ }
  }
  if (!UUID_RE.test(id)) return json({ status: "unavailable" });

  const admin = createAdminClient();
  const { data: post, error } = await admin
    .from("posts")
    .select("id, kind, caption, visibility, media_bucket, media_path, media_url, media_aspect, created_at, author:profiles!posts_user_id_fkey(username, display_name, avatar_url, is_private, is_verified)")
    .eq("id", id)
    .maybeSingle();
  if (error) return json({ status: "error" }, 500);
  // deno-lint-ignore no-explicit-any
  const author = (post as any)?.author;
  if (!post || !author) return json({ status: "unavailable" });
  if (post.visibility !== "public" || author.is_private) return json({ status: "restricted" });

  let image: string | null = null;
  if (post.kind === "photo") {
    if (post.media_bucket === "private-media" && post.media_path) {
      const { data } = await admin.storage.from("private-media").createSignedUrl(post.media_path, 3600);
      image = data?.signedUrl ?? null;
    } else {
      image = post.media_url ?? null;
    }
  }

  return json({
    status: "public",
    kind: post.kind,
    caption: String(post.caption ?? "").slice(0, 280),
    image,
    aspect: post.media_aspect,
    createdAt: post.created_at,
    author: {
      username: author.username,
      name: author.display_name || author.username,
      avatar: author.avatar_url,
      verified: !!author.is_verified,
    },
  });
});
