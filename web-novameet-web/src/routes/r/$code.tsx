import { createFileRoute } from "@tanstack/react-router";

import { muted, NovaButton, NovaShell } from "@/components/NovaShell";
import { seo } from "@/lib/seo";
import { isValidFounderReferralCode } from "@/lib/founder-referral";

// Personal founder referrals are intentionally separate from founder invites at /i/.
export const Route = createFileRoute("/r/$code")({
  head: (ctx) => ({
    meta: [
      ...seo(ctx, {
        title: "Parrainage NovaMeet",
        description: "Rejoins NovaMeet avec le lien personnel d’un fondateur.",
        image: "/novameet-logo.png",
      }).meta,
      { name: "robots", content: "noindex" },
    ],
  }),
  component: Referral,
});

function Referral() {
  const { code } = Route.useParams();
  const username = code.toLowerCase();
  const valid = isValidFounderReferralCode(username);
  const appLink = valid ? `novameet://r/${encodeURIComponent(username)}` : "#";

  return (
    <NovaShell>
      {valid ? (
        <>
          <h1 className="text-2xl font-bold">Rejoins NovaMeet ✨</h1>
          <p className="mt-3" style={muted}>
            Ce lien personnel appartient à <strong className="text-white">@{username}</strong>.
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
            Après l’installation, revenez à ce même lien et ouvrez-le une seconde fois. Si cette page s’affiche encore, touchez « Ouvrir NovaMeet ». Le parrainage sera joint à la création du nouveau compte — aucun pseudo ni code à recopier.
          </p>
        </>
      ) : (
        <>
          <h1 className="text-2xl font-bold">Lien de parrainage invalide</h1>
          <p className="mt-3" style={muted}>Demande au fondateur de partager à nouveau son lien personnel NovaMeet.</p>
        </>
      )}
    </NovaShell>
  );
}
