import { requireAuth, createAdminClient, AuthError, corsHeaders } from "../_shared/auth.ts";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const { user } = await requireAuth(req);
    const admin = createAdminClient();

    // 1. Remove every file the user owns, in both buckets, including sub-folders
    //    (<uid>/..., <uid>/dm/<conversation>/...).
    const collect = async (bucket: string, folder: string): Promise<string[]> => {
      const out: string[] = [];
      for (let offset = 0; ; offset += 100) {
        const { data, error } = await admin.storage.from(bucket).list(folder, { limit: 100, offset });
        if (error) throw error;
        if (!data || data.length === 0) break;
        for (const entry of data) {
          const path = `${folder}/${entry.name}`;
          // Folders are returned without an id.
          if (entry.id === null) out.push(...(await collect(bucket, path)));
          else out.push(path);
        }
        if (data.length < 100) break;
      }
      return out;
    };
    for (const bucket of ["media", "private-media"]) {
      const paths = await collect(bucket, user.id);
      for (let i = 0; i < paths.length; i += 100) {
        const { error: removeError } = await admin.storage.from(bucket).remove(paths.slice(i, i + 100));
        if (removeError) throw removeError;
      }
    }

    // 2. Delete the auth user. profiles / posts / messages / follows cascade from it.
    const { error: deleteError } = await admin.auth.admin.deleteUser(user.id);
    if (deleteError) throw deleteError;

    return json({ deleted: true });
  } catch (err) {
    if (err instanceof AuthError) return json({ error: "Unauthorized" }, 401);
    console.error("delete-account failed", err);
    return json({ error: "La suppression du compte a échoué. Réessayez plus tard." }, 500);
  }
});
