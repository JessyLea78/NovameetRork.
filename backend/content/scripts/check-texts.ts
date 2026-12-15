// Vérifie backend/content/texts/*.json : nombres exacts, doublons normalisés, longueurs ≤280, thèmes, fenêtres.
// Usage : bun backend/content/scripts/check-texts.ts
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
const EXPECT: Record<string, number> = {
  "novameet.official": 100, "nova.funny": 100, "nova.beauty": 100, "nova.fashion": 100,
  "nova.gaming": 100, "nova.food": 100, "nova.animals": 100, "nova.buzz": 100,
  "nova.sport": 90, "nova.travel": 90, "nova.music": 90, "nova.world": 90,
};
const norm = (s: string) => s.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^\w\s]/g, " ").replace(/\s+/g, " ").trim();
const dir = join(import.meta.dir, "..", "texts");
const seen = new Map<string, string>(); let total = 0; const errors: string[] = [];
const perDay = new Map<string, number>();
for (const f of readdirSync(dir).filter(f => f.endsWith(".json")).sort()) {
  const u = f.replace(/\.json$/, "");
  const posts = JSON.parse(readFileSync(join(dir, f), "utf8"));
  if (EXPECT[u] !== posts.length) errors.push(`${u}: ${posts.length} != ${EXPECT[u]}`);
  const th = { standard: 0, christmas: 0, newyear: 0 };
  for (const p of posts) {
    total++; th[p.theme as keyof typeof th]++;
    if (!p.caption?.trim()) errors.push(`${u}: caption vide`);
    if (p.caption.length > 280) errors.push(`${u}: >280 (${p.caption.length}) ${p.caption.slice(0, 60)}`);
    const n = norm(p.caption);
    if (seen.has(n)) errors.push(`DOUBLON ${u} <-> ${seen.get(n)}: ${p.caption.slice(0, 70)}`);
    seen.set(n, u);
    if (!Array.isArray(p.hashtags) || p.hashtags.some((h: string) => h.includes("#") || !h.trim())) errors.push(`${u}: hashtag invalide ${JSON.stringify(p.hashtags)}`);
    const d = new Date(p.publish_at); if (isNaN(d.getTime())) errors.push(`${u}: date invalide ${p.publish_at}`);
    const key = `${u}|${p.publish_at.slice(0, 10)}`; perDay.set(key, (perDay.get(key) ?? 0) + 1);
    if (p.theme === "christmas" && !(p.publish_at >= "2026-12-18" && p.publish_at <= "2026-12-26T23:59:59Z")) errors.push(`${u}: Noël hors fenêtre ${p.publish_at}`);
    if (p.theme === "newyear" && !(p.publish_at >= "2026-12-30" && p.publish_at <= "2027-01-03T23:59:59Z")) errors.push(`${u}: Nouvel An hors fenêtre ${p.publish_at}`);
    if (p.caption.includes("  ")) errors.push(`${u}: double espace: ${p.caption.slice(0, 60)}`);
  }
  console.log(`${u}: ${posts.length} (std ${th.standard}, noel ${th.christmas}, nouvelan ${th.newyear}) ${posts[0].publish_at} -> ${posts[posts.length - 1].publish_at}`);
}
for (const [k, v] of perDay) if (v > 3) errors.push(`>3/jour ${k}: ${v}`);
console.log(`TOTAL: ${total} (attendu 1160), uniques normalisés: ${seen.size}`);
if (total !== 1160) errors.push(`total ${total}`);
if (errors.length) { console.error("ERREURS:\n" + errors.slice(0, 40).join("\n")); process.exit(1); }
console.log("OK: aucun doublon, longueurs et fenêtres valides, max 3/jour/profil.");
