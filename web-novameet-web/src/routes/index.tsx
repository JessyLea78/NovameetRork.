import { createFileRoute } from "@tanstack/react-router";

import { muted, NovaButton, NovaShell } from "@/components/NovaShell";
import { seo } from "@/lib/seo";

export const Route = createFileRoute("/")({
  head: (ctx) =>
    seo(ctx, {
      title: "NovaMeet — Meet beyond borders",
      description: "NovaMeet : rencontre, discute et partage avec le monde entier. Appels audio et vidéo, publications, jeux et NovaWorld.",
      image: "/novameet-logo.png",
      imageAlt: "Logo NovaMeet",
    }),
  component: Index,
});

function Index() {
  return (
    <NovaShell>
      <h1 className="text-3xl font-bold tracking-tight">NovaMeet</h1>
      <p className="mt-3 text-base" style={muted}>
        Rencontre, discute et partage avec le monde entier : messages, appels audio et vidéo, publications, jeux et NovaWorld.
      </p>
      <p className="mt-6 text-sm" style={muted}>
        Application iPhone et iPad — disponible sur l’App Store.
      </p>
      <NovaButton href="https://apps.apple.com/app/id6832345986">Télécharger sur l’App Store</NovaButton>
      <p className="mt-4 text-sm" style={muted}>
        Contact :{" "}
        <a className="underline" style={{ color: "#00BFFF" }} href="mailto:novameet.contact@gmail.com">
          novameet.contact@gmail.com
        </a>
      </p>
    </NovaShell>
  );
}
