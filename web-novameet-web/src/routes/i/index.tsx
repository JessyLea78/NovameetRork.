import { createFileRoute } from "@tanstack/react-router";

import { muted, NovaButton, NovaShell } from "@/components/NovaShell";
import { seo } from "@/lib/seo";

// An /i/ link without its invitation code is an incomplete founder invitation,
// never a referral. Keep the base URL friendly while /i/$code handles real invites.
export const Route = createFileRoute("/i/")({
  head: (ctx) => {
    const page = seo(ctx, {
      title: "Invitation fondateur NovaMeet",
      description: "Ouvre le lien complet envoyé par le fondateur pour utiliser son invitation.",
      image: "/novameet-logo.png",
    });
    return { ...page, meta: [...page.meta, { name: "robots", content: "noindex" }] };
  },
  component: IncompleteInvitation,
});

function IncompleteInvitation() {
  return (
    <NovaShell>
      <h1 className="text-2xl font-bold">Invitation fondateur incomplète</h1>
      <p className="mt-3" style={muted}>
        Le code manque à ce lien. Demande au fondateur de partager son lien d’invitation complet, au format /i/code.
      </p>
      <NovaButton href="/">Retour à NovaMeet</NovaButton>
    </NovaShell>
  );
}
