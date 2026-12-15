import { createFileRoute } from "@tanstack/react-router";

import { muted, NovaButton, NovaShell } from "@/components/NovaShell";
import { seo } from "@/lib/seo";

// Public link of a post. Opens the post in the app (Universal Link); the page itself reveals nothing about the
// post, so visibility rules are always enforced by the app.
export const Route = createFileRoute("/p/$id")({
  head: (ctx) => ({
    meta: [
      ...seo(ctx, { title: "Publication NovaMeet", description: "Ouvre cette publication dans NovaMeet.", image: "/novameet-logo.png" }).meta,
      { name: "robots", content: "noindex" },
    ],
  }),
  component: SharedPost,
});

function SharedPost() {
  const { id } = Route.useParams();
  const safe = /^[0-9a-fA-F-]{36}$/.test(id) ? id.toLowerCase() : "";
  return (
    <NovaShell>
      <h1 className="text-2xl font-bold">Une publication t’attend</h1>
      <p className="mt-3" style={muted}>
        Ouvre-la dans NovaMeet pour la voir, réagir et commenter.
      </p>
      <NovaButton href={safe ? `novameet://p/${safe}` : "novameet://"}>Ouvrir dans NovaMeet</NovaButton>
      <p className="mt-4 text-xs" style={muted}>
        Pas encore l’app ? NovaMeet arrive bientôt sur l’App Store.
      </p>
    </NovaShell>
  );
}
