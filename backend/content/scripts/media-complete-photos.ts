// Complète les photos du manifeste (cible 30/profil, dont 2 Noël) avec des requêtes élargies.
// Usage: bun backend/content/scripts/media-complete-photos.ts
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
const UA = "NovaMeetContentBot/1.0 (novameet.contact@gmail.com)";
const API = "https://commons.wikimedia.org/w/api.php";
const MANIFEST = new URL("../media/manifest.json", import.meta.url).pathname;
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
type Entry = Record<string, any>;

const EXTRA: Record<string, string[]> = {
  "novameet.official": ["christmas market europe evening", "christmas tree lights night", "snowy village winter evening", "city skyline sunset", "modern building architecture blue sky", "people laughing meeting city", "bicycle city street people", "festival crowd celebration city"],
  "nova.funny": ["funny dog playing water", "cute kitten playing", "goat kid jumping farm", "duckling swimming water", "puppy playing grass funny", "cat yawning funny", "squirrel eating funny", "penguin funny walking", "happy dog running field", "funny monkey animal", "sleeping cat funny", "baby elephant playing", "laughing", "funny face", "dog portrait", "cat portrait", "otter", "panda eating", "owl portrait", "hedgehog", "llama", "pug dog", "kitten sleeping", "parrot colorful"],
  "nova.beauty": ["makeup brushes cosmetics flatlay", "face cream skincare jar", "nail polish manicure beauty", "perfume bottle luxury photography", "spa stones orchid relax", "woman makeup portrait beauty", "lipstick red cosmetics", "skincare products plants natural", "hair salon beauty styling", "bath spa candles relaxation", "cosmetics", "makeup", "eye shadow palette", "beauty salon", "flower petals pink soft", "rose flowers closeup", "lavender field", "essential oil bottles", "soap handmade", "portrait woman smile natural light", "hairbrush", "mirror vanity", "cherry blossom pink", "tulips bouquet", "orchid flower"],
  "nova.food": ["food dish restaurant plate gourmet", "fresh vegetables market colorful", "bread bakery pastries", "cheese food photography", "fruit bowl fresh colorful", "pasta dish italian restaurant", "burger food photography", "chocolate dessert cake", "ice cream sundae colorful", "coffee cup café food", "salad bowl healthy food", "pizza oven cooking food", "seafood dish restaurant", "breakfast eggs toast food photography", "ramen noodle bowl food", "cake dessert celebration"],
  "nova.fashion": ["fashion model street style", "shoes sneakers fashion", "handbag leather fashion", "dress fashion model", "watch fashion accessory", "sunglasses fashion photography"],
  "nova.gaming": ["gaming setup neon room", "video game controller neon", "arcade machine retro gaming", "chess board game playing"],
  "nova.animals": ["fox wildlife nature", "deer forest wildlife", "butterfly colorful nature", "bear wildlife fishing"],
  "nova.buzz": ["fireworks night celebration sky", "rainbow sky landscape", "hot air balloons festival"],
  "nova.sport": ["tennis player sport action", "football soccer stadium action", "athlete running track"],
  "nova.travel": ["eiffel tower paris travel", "venice canal italy travel", "mountain village alps landscape"],
  "nova.music": ["drums music instrument concert", "saxophone music street", "dj music concert crowd"],
  "nova.world": ["waterfall nature landscape", "glacier ice landscape mountain", "night sky stars milky way"],
};
const XMAS = ["christmas market europe evening", "christmas decorations tree lights", "snow winter village landscape", "christmas snowman winter", "winter snow forest lights"];
const CAPS: Record<string, string[]> = {
  "novameet.official": ["NovaMeet, la communauté qui bouge ✨", "Le quotidien, en plus beau 📸", "Des moments qui rassemblent 💙"],
  "nova.funny": ["Impossible de ne pas sourire 😄", "Le roi de la grimace 👑", "Petite dose de bonne humeur ✨"],
  "nova.beauty": ["L’éclat dans les détails ✨", "Douceur et soin, en beauté 💄", "Un instant cocooning 🌸"],
  "nova.food": ["Ça donne faim, non ? 😋", "Recette du jour 🍽️", "Fait maison, fait avec amour 👨‍🍳", "Un régal pour les yeux 👀"],
};
const TAGS: Record<string, string[]> = {
  "novameet.official": ["NovaMeet", "Officiel", "Tech"], "nova.funny": ["Humour", "Funny", "Animaux"],
  "nova.beauty": ["Beauté", "Beauty", "Bien-être"], "nova.food": ["Food", "Cuisine", "Gourmand"],
  "nova.fashion": ["Mode", "Fashion", "Style"], "nova.gaming": ["Gaming", "JeuxVidéo", "Esport"],
  "nova.animals": ["Animaux", "Wildlife", "Nature"], "nova.buzz": ["Buzz", "Insolite", "Viral"],
  "nova.sport": ["Sport", "Muscle", "Performance"], "nova.travel": ["Voyage", "Travel", "Découverte"],
  "nova.music": ["Musique", "Music", "Concert"], "nova.world": ["Monde", "World", "Planète"],
};
const XMAS_CAPS = ["L’esprit de Noël est là 🎄", "Magie de Noël ✨", "Un hiver de conte de fées ❄️"];

function load(): Entry[] { try { return JSON.parse(readFileSync(MANIFEST, "utf8")); } catch { return []; } }
function save(m: Entry[]) { mkdirSync(dirname(MANIFEST), { recursive: true }); writeFileSync(MANIFEST, JSON.stringify(m, null, 1)); }
function licenseOk(s: string, u: string) {
  const x = (s || "").toLowerCase(), y = (u || "").toLowerCase();
  if (x.includes("nc") || x.includes("nd") || y.includes("/nc") || y.includes("/nd") || y.includes("nc-") || y.includes("nd-") || y.includes("by-nc") || y.includes("by-nd")) return false;
  return x.startsWith("cc0") || x.startsWith("public domain") || /^cc by( |$)/.test(x) || /^cc by-sa( |$)/.test(x);
}
const strip = (h: string) => (h || "").replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim();
const BANNED = /logo|poster|advert|map of|diagram|chart|stamp|banknote|signpost|road sign|scan|album cover|loc\.jpg/i;

async function search(query: string): Promise<any[]> {
  const out: any[] = []; let cont: string | undefined;
  for (let page = 0; page < 4; page++) {
    const p = new URLSearchParams({ action: "query", format: "json", generator: "search", gsrsearch: query + " filetype:bitmap", gsrnamespace: "6", gsrlimit: "50", prop: "imageinfo", iiprop: "url|size|mime|extmetadata", iiurlwidth: "1280" });
    if (cont) p.set("gsrcontinue", cont);
    const res = await fetch(API + "?" + p, { headers: { "User-Agent": UA, Accept: "application/json" } });
    if (!res.ok) throw new Error("HTTP " + res.status);
    const j: any = await res.json();
    for (const pg of Object.values(j?.query?.pages || {})) out.push(pg);
    cont = j?.continue?.gsrcontinue; await sleep(600); if (!cont) break;
  }
  return out;
}

const manifest = load();
const seenSource = new Set(manifest.map((e: any) => e.sourceUrl));
const seenMedia = new Set(manifest.map((e: any) => e.mediaUrl).filter(Boolean));
const countOf = (u: string) => manifest.filter((e) => e.username === u && e.kind === "photo").length;
const xmasOf = (u: string) => manifest.filter((e) => e.username === u && e.kind === "photo" && e.xmas).length;
let added = 0;

function tryAdd(u: string, pg: any, xmas: boolean): boolean {
  const ii = pg?.imageinfo?.[0]; if (!ii) return false;
  const em = ii.extmetadata || {};
  const licShort = strip(em.LicenseShortName?.value || ""); const licUrl = em.LicenseUrl?.value || "";
  if (!licenseOk(licShort, licUrl)) return false;
  const title: string = pg.title || ""; if (BANNED.test(title)) return false;
  const sourceUrl = ii.descriptionurl; if (!sourceUrl || seenSource.has(sourceUrl)) return false;
  const w = ii.width || 0, h = ii.height || 0; if (!w || !h) return false;
  if (!["image/jpeg", "image/png"].includes(ii.mime || "")) return false;
  if (w < 800 || h < 400) return false;
  const aspect = Math.round((w / h) * 1000) / 1000;
  if (aspect < 0.3 || aspect > 3.2) return false;
  if (!ii.thumburl || seenMedia.has(ii.thumburl)) return false;
  const artist = strip(em.Artist?.value || em.Credit?.value || "Wikimedia Commons").slice(0, 80);
  const caps = xmas ? XMAS_CAPS : (CAPS[u] || XMAS_CAPS);
  const caption = `${caps[manifest.length % caps.length]} 📷 ${artist} — ${licShort} via Wikimedia Commons`;
  manifest.push({ username: u, kind: "photo", title, sourceUrl, license: licShort, licenseUrl: licUrl, artist, mediaUrl: ii.thumburl, mediaPath: null, mediaBucket: "media", originalUrl: ii.url, width: w, height: h, aspect, caption, hashtags: [...(TAGS[u] || []), ...(xmas ? ["NovaChristmas", "Noel2026"] : [])], xmas });
  seenSource.add(sourceUrl); seenMedia.add(ii.thumburl); added++; return true;
}

for (const u of Object.keys(EXTRA).filter((k) => !process.env.ONLY || process.env.ONLY.split(',').includes(k))) {
  // Noël d'abord pour official (les autres l'ont déjà)
  if (xmasOf(u) < 2) {
    for (const q of XMAS) {
      if (xmasOf(u) >= 2) break;
      try { for (const pg of await search(q)) { if (xmasOf(u) >= 2) break; tryAdd(u, pg, true); } } catch (e) { console.error(u, q, String(e)); }
      save(manifest); await sleep(600);
    }
  }
  for (const q of EXTRA[u]) {
    if (countOf(u) >= 30) break;
    try { for (const pg of await search(q)) { if (countOf(u) >= 30) break; tryAdd(u, pg, false); } } catch (e) { console.error(u, q, String(e)); }
    save(manifest); await sleep(600);
  }
  console.log(`${u}: ${countOf(u)} (xmas ${xmasOf(u)})`); save(manifest);
}
console.log(`Ajoutés: ${added} total ${manifest.length}`);
