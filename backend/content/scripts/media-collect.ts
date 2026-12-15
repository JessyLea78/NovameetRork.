// Collecte Wikimedia Commons (API publique, sans clé) — photos (thumburl 1080px) et candidates vidéos.
// Usage: bun backend/content/scripts/media-collect.ts photos|videos
// Écrit backend/content/media/manifest.json au fur et à mesure (append + save après chaque requête).
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";

const UA = "NovaMeetContentBot/1.0 (novameet.contact@gmail.com)";
const API = "https://commons.wikimedia.org/w/api.php";
const MANIFEST = new URL("../media/manifest.json", import.meta.url).pathname;
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

type Entry = Record<string, any>;

const QUERIES: Record<string, { photo: string[]; video: string[]; tags: string[]; caps: string[] }> = {
  "novameet.official": {
    photo: ["city skyline night lights", "modern architecture building", "smartphone technology closeup", "people working laptop office window"],
    video: ["city timelapse night", "aerial city view drone", "technology office work"],
    tags: ["NovaMeet", "Officiel", "Tech"],
    caps: ["NovaMeet, la communauté qui bouge ✨", "Le quotidien, en plus beau 📸", "Des moments qui rassemblent 💙", "Le meilleur du web, ici 🌟", "Bienvenue dans l’univers NovaMeet ✨"],
  },
  "nova.funny": {
    photo: ["funny dog smiling", "funny cat expression", "duck funny animal", "goat funny face"],
    video: ["funny dog playing", "cat playing funny", "goat jumping animal"],
    tags: ["Humour", "Funny", "Animaux"],
    caps: ["Impossible de ne pas sourire 😄", "Le roi de la grimace 👑", "Petite dose de bonne humeur ✨", "Il a tout compris à la vie 😂", "Moment mignon garanti 🐾"],
  },
  "nova.beauty": {
    photo: ["makeup cosmetics brushes", "perfume bottle flowers", "spa orchid towel wellness", "lipstick makeup products"],
    video: ["makeup cosmetics application", "spa wellness relax", "perfume flowers beauty"],
    tags: ["Beauté", "Beauty", "Bien-être"],
    caps: ["L’éclat dans les détails ✨", "Douceur et soin, en beauté 💄", "Un instant cocooning 🌸", "La beauté commence par un sourire 💅", "Petit rituel qui fait du bien 🪷"],
  },
  "nova.fashion": {
    photo: ["fashion shoes store", "clothing rack boutique fashion", "handbag fashion accessory", "dress mannequin fashion"],
    video: ["fashion runway model", "clothing store fashion", "fashion street style"],
    tags: ["Mode", "Fashion", "Style"],
    caps: ["Le style, c’est dans le détail 👗", "Tendance du moment ✨", "Look du jour, on valide 👠", "L’élégance au quotidien 👜", "La mode comme art de vivre ✨"],
  },
  "nova.gaming": {
    photo: ["video game controller", "retro gaming arcade console", "esports gaming arena", "board game chess playing"],
    video: ["video game gameplay", "arcade games playing", "gaming controller playing"],
    tags: ["Gaming", "JeuxVidéo", "Esport"],
    caps: ["Prêt pour la partie ? 🎮", "Niveau suivant débloqué 🕹️", "La fixe, on joue ! 🎯", "Gaming vibes à fond 🔥", "Qui sera le champion ? 🏆"],
  },
  "nova.food": {
    photo: ["gourmet dish food photography", "fresh bakery croissant pastry", "colorful fruit market food", "pizza pasta italian food"],
    video: ["cooking food preparation chef", "baking pastry cooking", "grilling food barbecue"],
    tags: ["Food", "Cuisine", "Gourmand"],
    caps: ["Ça donne faim, non ? 😋", "Recette du jour 🍽️", "Fait maison, fait avec amour 👨‍🍳", "Un régal pour les yeux 👀", "La cuisine, c’est du bonheur ✨"],
  },
  "nova.animals": {
    photo: ["wildlife animal nature", "elephant savanna wildlife", "owl bird wildlife", "red panda animal"],
    video: ["elephant wildlife savanna", "penguin animal wildlife", "horse running animal"],
    tags: ["Animaux", "Wildlife", "Nature"],
    caps: ["La nature en pleine beauté 🦁", "Regardez-le, il est magnifique ✨", "Le monde sauvage nous émerveille 🌍", "Un regard qui en dit long 🦉", "Nos amis les bêtes 🐾"],
  },
  "nova.buzz": {
    photo: ["rocket launch space", "drone flying sky", "hot air balloon colorful", "vintage car classic"],
    video: ["rocket launch", "drone aerial flying", "hot air balloon flight"],
    tags: ["Buzz", "Insolite", "Viral"],
    caps: ["Vous avez vu ça ? 😱", "Le buzz du moment 🔥", "Incroyable mais vrai ✨", "Tout le monde en parle 📣", "Le moment dont tout le monde parle 👀"],
  },
  "nova.sport": {
    photo: ["cycling race sport", "marathon running race", "stadium sport crowd", "swimmingpool athlete sport"],
    video: ["cycling race peloton", "marathon runners race", "surfing wave sport"],
    tags: ["Sport", "Muscle", "Performance"],
    caps: ["L’effort paie toujours 🏃", "Objectif : aller plus loin 💪", "Esprit d’équipe avant tout 🏆", "La gagne se construit chaque jour 🔥", "Bravo champion ! 🥇"],
  },
  "nova.travel": {
    photo: ["beautiful landscape mountains lake", "city landmark travel europe", "tropical beach paradise", "old town street europe travel"],
    video: ["mountain landscape aerial drone", "beach waves coast aerial", "city timelapse travel"],
    tags: ["Voyage", "Travel", "Découverte"],
    caps: ["Envie d’évasion ? ✈️", "Un décor de carte postale 🏔️", "Le voyage commence ici 🌍", "Souvenirs inoubliables 📸", "La beauté du monde entier ✨"],
  },
  "nova.music": {
    photo: ["guitar music instrument", "piano music instrument", "concert stage music lights", "violin music instrument"],
    video: ["guitar playing musician", "piano playing music", "concert music performance"],
    tags: ["Musique", "Music", "Concert"],
    caps: ["La musique adoucit tout 🎵", "Frissons garantis 🎶", "Le son qui fait vibrer ✨", "Encore une belle mélodie 🎧", "La bande-son de nos vies 🎼"],
  },
  "nova.world": {
    photo: ["planet earth space", "aurora borealis northern lights", "volcano landscape nature", "desert dunes landscape"],
    video: ["earth space planet", "aurora borealis northern lights", "ocean waves nature"],
    tags: ["Monde", "World", "Planète"],
    caps: ["Notre planète est incroyable 🌍", "Des paysages à couper le souffle ✨", "Le monde vu d’ailleurs 🚀", "La nature dans toute sa splendeur 🌌", "Émerveillement garanti 💫"],
  },
};
const XMAS_QUERIES = ["christmas market europe evening", "christmas decorations lights tree", "snow winter landscape village"];
const XMAS_CAPS = ["L’esprit de Noël est là 🎄", "Magie de Noël ✨", "Un hiver de conte de fées ❄️", "Les lumières de Noël scintillent 🎅", "Douceur d’hiver et chocolat chaud ☕"];

function loadManifest(): Entry[] {
  if (!existsSync(MANIFEST)) return [];
  try { return JSON.parse(readFileSync(MANIFEST, "utf8")); } catch { return []; }
}
function saveManifest(m: Entry[]) {
  mkdirSync(dirname(MANIFEST), { recursive: true });
  writeFileSync(MANIFEST, JSON.stringify(m, null, 1));
}

function licenseOk(short: string, url: string): boolean {
  const s = (short || "").toLowerCase(); const u = (url || "").toLowerCase();
  if (s.includes("nc") || s.includes("nd") || u.includes("/nc") || u.includes("/nd") || u.includes("nc-") || u.includes("nd-")) return false;
  return s.startsWith("cc0") || s.startsWith("public domain") || /^cc by( |\b|$)/.test(s) || /^cc by-sa( |\b|$)/.test(s);
}
const stripHtml = (h: string) => (h || "").replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim();
const BANNED = /logo|poster|advert|map of|diagram|chart|locust|stamp|coin |banknote|signpost|road sign|textbook|scan|loc\.jpg|cover|album/i;

async function commonsSearch(query: string, kind: string, limit = 50): Promise<any[]> {
  const out: any[] = []; let cont: string | undefined; let pages = 0;
  while (pages < 4) {
    const p = new URLSearchParams({
      action: "query", format: "json", generator: "search",
      gsrsearch: query + (kind === "video" ? " filetype:video" : " filetype:bitmap"),
      gsrnamespace: "6", gsrlimit: String(limit), prop: "imageinfo",
      iiprop: "url|size|mime|extmetadata|derivatives", iiurlwidth: "1080",
    });
    if (cont) p.set("gsrcontinue", cont);
    const res = await fetch(API + "?" + p, { headers: { "User-Agent": UA, Accept: "application/json" } });
    if (!res.ok) throw new Error("Commons HTTP " + res.status);
    const j: any = await res.json();
    const pagesObj = j?.query?.pages || {};
    for (const pg of Object.values<any>(pagesObj)) out.push(pg);
    cont = j?.continue?.gsrcontinue;
    pages++;
    await sleep(600);
    if (!cont) break;
  }
  return out;
}

function parseInfo(pg: any) {
  const ii = pg?.imageinfo?.[0]; if (!ii) return null;
  const em = ii.extmetadata || {};
  const licShort = stripHtml(em.LicenseShortName?.value || "");
  const licUrl = em.LicenseUrl?.value || "";
  const artist = stripHtml(em.Artist?.value || em.Credit?.value || "Wikimedia Commons").slice(0, 80);
  return { ii, licShort, licUrl, artist };
}

async function main() {
  const mode = process.argv[2] === "videos" ? "video" : "photo";
  const manifest = loadManifest();
  const seenSource = new Set(manifest.map((e) => e.sourceUrl));
  const seenMedia = new Set(manifest.map((e) => e.mediaUrl).filter(Boolean));
  let added = 0;

  for (const [username, cfg] of Object.entries(QUERIES)) {
    const target = mode === "photo" ? 30 : 40;
    const countOf = () => manifest.filter((e) => e.username === username && e.kind === mode).length;
    const isXmasSlot = (e: Entry) => e.xmas;
    const xmasCount = () => manifest.filter((e) => e.username === username && e.kind === mode && e.xmas).length;
    const regularTarget = target - 2; // 2 slots Noël/hiver par profil, inclus dans le total

    const tryAdd = (pg: any, xmas: boolean) => {
      const parsed = parseInfo(pg); if (!parsed) return false;
      const { ii, licShort, licUrl, artist } = parsed;
      if (!licenseOk(licShort, licUrl)) return false;
      const title: string = pg.title || "";
      if (BANNED.test(title)) return false;
      const sourceUrl = ii.descriptionurl; if (!sourceUrl || seenSource.has(sourceUrl)) return false;
      const w = ii.width || 0, h = ii.height || 0;
      if (!w || !h) return false;
      const aspect = Math.round((w / h) * 1000) / 1000;
      const caps = xmas ? XMAS_CAPS : cfg.caps;
      const n = manifest.length;
      const caption = `${caps[n % caps.length]} 📷 ${artist} — ${licShort} via Wikimedia Commons`;
      const hashtags = [...cfg.tags, ...(xmas ? ["NovaChristmas", "Noel2026"] : [])];
      if (mode === "photo") {
        if (!["image/jpeg", "image/png"].includes(ii.mime || "")) return false;
        if (w < 1000 || h < 500) return false;
        if (aspect < 0.35 || aspect > 3) return false;
        if (!ii.thumburl) return false;
        if (seenMedia.has(ii.thumburl)) return false;
        manifest.push({ username, kind: "photo", title, sourceUrl, license: licShort, licenseUrl: licUrl, artist, mediaUrl: ii.thumburl, mediaPath: null, mediaBucket: "media", originalUrl: ii.url, width: w, height: h, aspect, caption, hashtags, xmas });
        seenMedia.add(ii.thumburl);
      } else {
        if (!["video/webm", "video/ogg", "application/ogg"].includes(ii.mime || "")) return false;
        if ((ii.size || 0) > 35_000_000) return false; // évite les originaux géants (budget/egress)
        // choisir la dérivée webm la plus proche de 720p si disponible
        const derivs = (ii.derivatives || []).filter((d: any) => /webm|ogv/.test(d.type || d.mime || d.src || ""));
        const pick = derivs.slice().sort((a: any, b: any) => Math.abs((a.width || 0) - 720) - Math.abs((b.width || 0) - 720))[0];
        const src = pick?.src || ii.url;
        manifest.push({ username, kind: "video_candidate", title, sourceUrl, license: licShort, licenseUrl: licUrl, artist, mediaUrl: null, mediaPath: null, mediaBucket: "media", originalUrl: src, originalSize: pick?.size || ii.size, width: pick?.width || w, height: pick?.height || h, aspect, caption, hashtags, xmas, segmentsDone: 0, status: "candidate" });
      }
      seenSource.add(sourceUrl);
      added++;
      return true;
    };

    // 1) requêtes régulières
    for (const q of cfg[mode === "photo" ? "photo" : "video"]) {
      if (countOf() >= target) break;
      try {
        const results = await commonsSearch(q, mode);
        for (const pg of results) {
          if (countOf() >= target) break;
          const curXmas = xmasCount();
          // réserver 2 slots xmas: n'ajouter du régulier que si on ne dépasse pas regularTarget, sauf si xmas déjà plein
          if (curXmas < 2 && countOf() >= regularTarget) continue;
          tryAdd(pg, false);
        }
        saveManifest(manifest);
      } catch (e) { console.error("[commons]", username, q, String(e)); }
      await sleep(600);
    }
    // 2) Noël/hiver (2 par profil)
    if (mode === "photo" || mode === "video") {
      for (const q of XMAS_QUERIES) {
        if (xmasCount() >= 2) break;
        try {
          const results = await commonsSearch(q, mode);
          for (const pg of results) {
            if (xmasCount() >= 2) break;
            tryAdd(pg, true);
          }
          saveManifest(manifest);
        } catch (e) { console.error("[commons-xmas]", username, q, String(e)); }
        await sleep(600);
      }
    }
    // 3) complément régulier si Noël insuffisant (on garde le total, sans inventer)
    for (const q of cfg[mode === "photo" ? "photo" : "video"]) {
      if (countOf() >= target) break;
      try {
        const results = await commonsSearch(q, mode, 50);
        for (const pg of results) { if (countOf() >= target) break; tryAdd(pg, false); }
        saveManifest(manifest);
      } catch {}
      await sleep(600);
    }
    console.log(`[${mode}] ${username}: ${countOf()} (xmas ${xmasCount()})`);
    saveManifest(manifest);
  }
  console.log(`Ajoutés: ${added} — total manifeste: ${manifest.length}`);
}
await main();
