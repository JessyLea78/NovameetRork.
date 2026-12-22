import { createFileRoute } from "@tanstack/react-router";

// Universal Links: lets iOS open these paths directly in the NovaMeet app (team RDJBD672X4).
const AASA = {
  applinks: {
    details: [
      {
        appIDs: ["RDJBD672X4.app.rork.vfshalqd7dzrrfyc7qzi1"],
        components: [
          { "/": "/p/*", comment: "Publications partagées" },
          { "/": "/i/*", comment: "Invitations fondateur" },
          { "/": "/r/*", comment: "Parrainages personnels" },
          { "/": "/auth/callback", comment: "Retour des e-mails de connexion" },
        ],
      },
    ],
  },
};

export const Route = createFileRoute("/.well-known/apple-app-site-association")({
  server: {
    handlers: {
      GET: () =>
        new Response(JSON.stringify(AASA), {
          headers: { "content-type": "application/json", "cache-control": "public, max-age=3600" },
        }),
    },
  },
});
