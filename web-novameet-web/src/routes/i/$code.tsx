import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";

import { muted, NovaButton, NovaShell } from "@/components/NovaShell";
import { seo } from "@/lib/seo";

// Founder invitation only. Personal referral links use the separate /r/$code route.
export const Route = createFileRoute("/i/$code")({
  head: (ctx) => ({
    meta: [
      ...seo(ctx, {
        title: "Invitation NovaMeet",
        description: "Tu as reçu une invitation personnelle pour devenir membre fondateur de NovaMeet.",
        image: "/novameet-logo.png",
      }).meta,
      { name: "robots", content: "noindex" },
    ],
  }),
  component: Invite,
});

function Invite() {
  const { code } = Route.useParams();
  // Short codes are case-insensitive; the legacy 64-hex token is case-sensitive.
  const safe = code.replace(/[^A-Za-z0-9_-]/g, "").slice(0, 64);
  const isLongToken = /^[0-9a-fA-F]{64}$/.test(safe);
  const clean = isLongToken ? safe : safe.toUpperCase();
  const appLink = `novameet://founder-invite?${isLongToken ? "token" : "code"}=${encodeURIComponent(clean)}`;
  const [copied, setCopied] = useState(false);
  return (
    <NovaShell>
      <h1 className="text-2xl font-bold">Invitation fondateur NovaMeet ✨</h1>
      <p className="mt-3" style={muted}>
        Rejoins les membres fondateurs avec ce code d’invitation :
      </p>
      <button
        type="button"
        onClick={() => {
          void navigator.clipboard?.writeText(clean).then(() => setCopied(true));
        }}
        className="mt-5 w-full rounded-2xl border px-4 py-4 font-mono text-2xl font-bold tracking-[0.2em]"
        style={{ borderColor: "rgba(0,191,255,0.5)", color: "#00BFFF", background: "rgba(0,191,255,0.06)" }}
      >
        {clean}
      </button>
      <p className="mt-2 text-xs" style={muted}>
        {copied ? "Code copié ✅" : "Touchez le code pour le copier"}
      </p>
      <NovaButton href={appLink}>Ouvrir NovaMeet</NovaButton>
      <a
        href="https://apps.apple.com/app/id6832345986"
        className="mt-3 inline-flex w-full items-center justify-center rounded-2xl border px-5 py-4 text-base font-semibold text-white"
        style={{ borderColor: "rgba(234,198,106,0.6)" }}
      >
        Télécharger sur l’App Store
      </a>
      <p className="mt-4 text-xs" style={muted}>
        Pas encore l’app ? Installe NovaMeet depuis l’App Store, puis rouvre ce lien ou saisis ce code dans Profil › Invitations.
      </p>
    </NovaShell>
  );
}
