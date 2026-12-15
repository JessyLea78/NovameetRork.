// NovaMeet end-to-end test of photos & videos in direct messages, with the two REAL review accounts
// (demo + Yuki) against the live Supabase project. It replays exactly what the iOS app does:
//   1. upload to private-media/<uid>/dm/<conversation>/<uuid>.<ext> through the Storage REST endpoint
//      with the user's access token (same request as MediaService.uploadDMFile, which streams progress),
//   2. insert the message row (media_kind photo|video, media_thumb_path, media_duration),
//   3. the other member reads it, signs URLs and downloads the real bytes,
//   4. a third account (temporary) is refused everywhere,
//   5. a brand-new sign-in later still finds and plays everything (persistence),
//   6. every test row and file is removed at the end.
//
// Files needed in the current directory: anon.key, service.key, yuki.pw, dm_photo.jpg, dm_thumb.jpg, dm_clip.mp4
// (dm_clip.mp4 = H.264 + AAC, made with ffmpeg). Run from a scratch folder outside the project:
//   cd $TMPDIR/e2e && cp <project>/backend/tests/e2e_dm_media.ts . && bun e2e_dm_media.ts
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { readFileSync, writeFileSync } from "node:fs";
import { execSync } from "node:child_process";

const URL_ = "https://konpsvqdyqrbmcfefabu.supabase.co";
const ANON = readFileSync("anon.key", "utf8").trim();
const SERVICE = readFileSync("service.key", "utf8").trim();
const DEMO = { email: "review.demo@novameet.app", password: "Nova-0b61ae8b-Review7" };
const YUKI = { email: "yuki.demo@novameet.app", password: readFileSync("yuki.pw", "utf8").trim() };
const photo = readFileSync("dm_photo.jpg");
const thumb = readFileSync("dm_thumb.jpg");
const clip = readFileSync("dm_clip.mp4");

const admin = createClient(URL_, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
const newClient = () => createClient(URL_, ANON, { auth: { persistSession: false, autoRefreshToken: false } });

const results: { name: string; ok: boolean; detail?: string }[] = [];
const check = (name: string, ok: boolean, detail?: unknown) =>
  results.push({ name, ok, detail: ok ? undefined : typeof detail === "string" ? detail : JSON.stringify(detail) });

async function signIn(creds: { email: string; password: string }) {
  const c = newClient();
  const { data, error } = await c.auth.signInWithPassword(creds);
  if (error || !data.session) throw new Error(`sign-in ${creds.email}: ${error?.message}`);
  return { c, id: data.user.id, token: data.session.access_token };
}

/** Same request as MediaService.uploadDMFile in the app. */
async function restUpload(token: string, path: string, body: Uint8Array, type: string) {
  const r = await fetch(`${URL_}/storage/v1/object/private-media/${path}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, apikey: ANON, "Content-Type": type, "Cache-Control": "max-age=31536000", "x-upsert": "false" },
    body,
  });
  return { status: r.status, text: await r.text() };
}

async function download(c: SupabaseClient, path: string) {
  const { data, error } = await c.storage.from("private-media").createSignedUrl(path, 3600);
  if (error || !data) return { error: error?.message ?? "no url" };
  const r = await fetch(data.signedUrl);
  const buf = new Uint8Array(await r.arrayBuffer());
  return { status: r.status, size: buf.length, type: r.headers.get("content-type"), buf };
}

const uploaded: string[] = [];
const messageIds: string[] = [];
let thirdId: string | null = null;
try {
  const demo = await signIn(DEMO);
  const yuki = await signIn(YUKI);
  check("Connexion des deux vrais comptes (demo, Yuki)", true);

  const { data: conv, error: ce } = await demo.c.rpc("get_or_create_direct_conversation", { other: yuki.id });
  check("Conversation demo ↔ Yuki", !ce && !!conv, ce?.message);
  const folder = `${demo.id}/dm/${conv}`;

  // ---------- Photo (gallery or camera, same path) ----------
  const photoPath = `${folder}/${crypto.randomUUID()}.jpg`;
  const up1 = await restUpload(demo.token, photoPath, photo, "image/jpeg");
  check("Photo : envoi dans le dossier privé de la conversation", up1.status === 200, up1);
  if (up1.status === 200) uploaded.push(photoPath);
  const { data: m1, error: e1 } = await demo.c.from("messages").insert({
    conversation_id: conv, sender_id: demo.id, body: "📷 Photo", media_path: photoPath, media_bucket: "private-media", media_kind: "photo",
  }).select("id").single();
  check("Photo : message enregistré", !e1 && !!m1, e1?.message);
  if (m1) messageIds.push(m1.id);

  // ---------- Video + poster ----------
  const thumbPath = `${folder}/${crypto.randomUUID()}.jpg`;
  const videoPath = `${folder}/${crypto.randomUUID()}.mp4`;
  const up2 = await restUpload(demo.token, thumbPath, thumb, "image/jpeg");
  const up3 = await restUpload(demo.token, videoPath, clip, "video/mp4");
  check("Vidéo : miniature envoyée", up2.status === 200, up2);
  check("Vidéo : MP4 envoyé", up3.status === 200, up3);
  if (up2.status === 200) uploaded.push(thumbPath);
  if (up3.status === 200) uploaded.push(videoPath);
  const { data: m2, error: e2 } = await demo.c.from("messages").insert({
    conversation_id: conv, sender_id: demo.id, body: "🎥 Vidéo", media_path: videoPath, media_bucket: "private-media",
    media_kind: "video", media_thumb_path: thumbPath, media_duration: 6,
  }).select("id").single();
  check("Vidéo : message enregistré (miniature + durée)", !e2 && !!m2, e2?.message);
  if (m2) messageIds.push(m2.id);

  // ---------- Recipient reads + downloads ----------
  const { data: rows } = await yuki.c.from("messages").select("*").in("id", messageIds);
  const vRow = rows?.find((r: any) => r.media_kind === "video");
  check("Yuki voit les 2 messages médias", rows?.length === 2, rows?.length);
  check("Yuki reçoit miniature et durée", vRow?.media_thumb_path === thumbPath && Number(vRow?.media_duration) === 6, vRow);
  const dPhoto = await download(yuki.c, photoPath);
  check("Yuki télécharge la photo (taille et type exacts)", dPhoto.status === 200 && dPhoto.size === photo.length && dPhoto.type === "image/jpeg", { ...dPhoto, buf: undefined });
  const dThumb = await download(yuki.c, thumbPath);
  check("Yuki télécharge la miniature", dThumb.status === 200 && dThumb.size === thumb.length, { ...dThumb, buf: undefined });
  const dVideo = await download(yuki.c, videoPath);
  check("Yuki télécharge la vidéo (taille et type exacts)", dVideo.status === 200 && dVideo.size === clip.length && dVideo.type === "video/mp4", { ...dVideo, buf: undefined });
  if (dVideo.buf) {
    writeFileSync("dm_received.mp4", dVideo.buf);
    const streams = execSync("ffprobe -v error -show_entries stream=codec_type,codec_name -of csv=p=0 dm_received.mp4").toString();
    check("Vidéo reçue lisible avec image H.264 et son AAC", streams.includes("h264,video") && streams.includes("aac,audio"), streams);
  }
  // Streaming players ask for byte ranges.
  const { data: signed } = await yuki.c.storage.from("private-media").createSignedUrl(videoPath, 3600);
  if (signed) {
    const r = await fetch(signed.signedUrl, { headers: { Range: "bytes=0-1023" } });
    await r.arrayBuffer();
    check("Vidéo : lecture progressive (requêtes partielles)", r.status === 206, r.status);
  }

  // ---------- Guards ----------
  const yukiIntoDemo = await restUpload(yuki.token, `${demo.id}/dm/${conv}/${crypto.randomUUID()}.mp4`, clip, "video/mp4");
  check("Refus : envoi dans le dossier d'un autre membre", yukiIntoDemo.status >= 400, yukiIntoDemo.status);
  const badType = await restUpload(demo.token, `${folder}/${crypto.randomUUID()}.exe`, photo, "application/octet-stream");
  check("Refus : type de fichier non autorisé", badType.status >= 400, badType.status);
  const { error: forged } = await yuki.c.from("messages").insert({
    conversation_id: conv, sender_id: yuki.id, body: "🎥 Vidéo", media_path: `${yuki.id}/dm/${conv}/x.mp4`, media_bucket: "private-media",
    media_kind: "video", media_thumb_path: thumbPath,
  });
  check("Refus : miniature prise dans le dossier de quelqu'un d'autre", !!forged, "accepted");

  const email = `dmmedia-e2e-${Date.now().toString(36)}@novameet.test`;
  const pw = `Nova-${crypto.randomUUID().slice(0, 8)}-Q9`;
  const { data: u } = await admin.auth.admin.createUser({ email, password: pw, email_confirm: true,
    user_metadata: { username: `dm_e2e_${Date.now().toString(36)}`, first_name: "Tiers", birth_date: "1990-01-01", country: "FR", language: "fr" } });
  thirdId = u.user?.id ?? null;
  const third = await signIn({ email, password: pw });
  const tPhoto = await download(third.c, photoPath);
  const tVideo = await download(third.c, videoPath);
  check("Tiers : aucune URL signée pour la photo", "error" in tPhoto && !("status" in tPhoto), tPhoto);
  check("Tiers : aucune URL signée pour la vidéo", "error" in tVideo && !("status" in tVideo), tVideo);
  const { data: tRows } = await third.c.from("messages").select("id").in("id", messageIds);
  check("Tiers : ne voit pas les messages", (tRows?.length ?? 0) === 0, tRows);
  const tUp = await restUpload(third.token, `${third.id}/dm/${conv}/${crypto.randomUUID()}.jpg`, photo, "image/jpeg");
  check("Tiers : ne peut pas déposer de fichier dans la conversation", tUp.status >= 400, tUp.status);
  const anonRead = await fetch(`${URL_}/storage/v1/object/public/private-media/${videoPath}`);
  await anonRead.arrayBuffer();
  check("Aucun accès public direct au fichier", anonRead.status >= 400, anonRead.status);

  // ---------- Persistence: fresh sign-ins (= app reopened) ----------
  await demo.c.auth.signOut(); await yuki.c.auth.signOut();
  const yuki2 = await signIn(YUKI);
  const demo2 = await signIn(DEMO);
  const { data: again } = await yuki2.c.from("messages").select("*").eq("conversation_id", conv).order("created_at", { ascending: false }).limit(20);
  const found = (again ?? []).filter((r: any) => messageIds.includes(r.id));
  check("Après reconnexion : Yuki retrouve photo et vidéo", found.length === 2, found.length);
  const v2 = await download(yuki2.c, videoPath);
  check("Après reconnexion : la vidéo se télécharge toujours", v2.status === 200 && v2.size === clip.length, { ...v2, buf: undefined });
  const s2 = await download(demo2.c, photoPath);
  check("Après reconnexion : l'expéditeur relit sa photo", s2.status === 200 && s2.size === photo.length, { ...s2, buf: undefined });
} catch (e) {
  check("Exécution sans exception", false, String(e));
} finally {
  // ---------- Cleanup ----------
  if (messageIds.length) await admin.from("messages").delete().in("id", messageIds);
  if (uploaded.length) await admin.storage.from("private-media").remove(uploaded);
  if (thirdId) await admin.auth.admin.deleteUser(thirdId);
  const { count } = await admin.from("messages").select("id", { count: "exact", head: true }).in("id", messageIds.length ? messageIds : ["00000000-0000-0000-0000-000000000000"]);
  check("Nettoyage : messages de test supprimés", (count ?? 0) === 0, count);
}

const failed = results.filter((r) => !r.ok);
for (const r of results) console.log(`${r.ok ? "OK  " : "FAIL"} ${r.name}${r.detail ? " — " + r.detail : ""}`);
console.log(`\n${results.length - failed.length}/${results.length} OK`);
process.exit(failed.length ? 1 : 0);
