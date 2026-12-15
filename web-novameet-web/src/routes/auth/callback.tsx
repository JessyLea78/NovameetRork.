import { createFileRoute } from "@tanstack/react-router";
import { useEffect, useState } from "react";

import { muted, NovaButton, NovaShell } from "@/components/NovaShell";
import { seo } from "@/lib/seo";

// Landing page of every NovaMeet authentication e-mail (sign-up confirmation, password reset, e-mail change).
// Supabase has already verified the link before redirecting here; this page only hands the result back to the app
// (novameet://login-callback with the same query and fragment) and explains what happened in French.
export const Route = createFileRoute("/auth/callback")({
  head: (ctx) => ({ meta: [...seo(ctx, { title: "NovaMeet — Confirmation" }).meta, { name: "robots", content: "noindex" }] }),
  component: AuthCallback,
});

type Flow = "signup" | "recovery" | "email_change" | "magiclink" | "unknown";

type State = { status: "loading" } | { status: "error"; message: string } | { status: "ok"; flow: Flow; appUrl: string };

function readState(): State {
  const search = new URLSearchParams(window.location.search);
  const hash = new URLSearchParams(window.location.hash.replace(/^#/, ""));
  const get = (k: string) => search.get(k) ?? hash.get(k);

  const errorCode = get("error_code") ?? get("error");
  if (errorCode) {
    const expired = errorCode.includes("expired") || (get("error_description") ?? "").toLowerCase().includes("expired");
    return {
      status: "error",
      message: expired
        ? "Ce lien a expiré ou a déjà été utilisé. Retourne dans NovaMeet pour en demander un nouveau."
        : "Ce lien n’est pas valide. Retourne dans NovaMeet pour en demander un nouveau.",
    };
  }
  const raw = get("flow") ?? get("type") ?? "unknown";
  const flow: Flow = (["signup", "recovery", "email_change", "magiclink"] as const).find((f) => f === raw) ?? "unknown";
  const appUrl = `novameet://login-callback${window.location.search}${window.location.hash}`;
  return { status: "ok", flow, appUrl };
}

const copy: Record<Flow, { title: string; body: string; button: string }> = {
  signup: {
    title: "Adresse e-mail confirmée ✅",
    body: "Bienvenue sur NovaMeet ! Ton adresse est vérifiée. Ouvre l’app pour continuer — si elle ne s’ouvre pas, connecte-toi simplement avec ton e-mail et ton mot de passe.",
    button: "Ouvrir NovaMeet",
  },
  recovery: {
    title: "Nouveau mot de passe",
    body: "Ouvre ce lien sur l’iPhone ou l’iPad où NovaMeet est installé : l’app te demandera de choisir ton nouveau mot de passe. Tu peux aussi utiliser le code reçu par e-mail directement dans l’app.",
    button: "Choisir mon mot de passe",
  },
  email_change: {
    title: "Nouvelle adresse confirmée ✅",
    body: "Ton adresse e-mail NovaMeet a bien été modifiée. Ouvre l’app pour continuer.",
    button: "Ouvrir NovaMeet",
  },
  magiclink: {
    title: "Connexion",
    body: "Ouvre NovaMeet pour terminer ta connexion.",
    button: "Ouvrir NovaMeet",
  },
  unknown: {
    title: "C’est fait ✅",
    body: "Ouvre NovaMeet pour continuer.",
    button: "Ouvrir NovaMeet",
  },
};

function AuthCallback() {
  const [state, setState] = useState<State>({ status: "loading" });

  useEffect(() => {
    const s = readState();
    setState(s);
    // Try to hand the session back to the installed app straight away (iOS shows its own prompt if needed).
    if (s.status === "ok" && /iPhone|iPad|iPod|Macintosh/.test(navigator.userAgent) && "ontouchend" in document) {
      const t = window.setTimeout(() => {
        window.location.href = s.appUrl;
      }, 600);
      return () => window.clearTimeout(t);
    }
    return undefined;
  }, []);

  if (state.status === "loading") {
    return (
      <NovaShell>
        <p style={muted}>Un instant…</p>
      </NovaShell>
    );
  }
  if (state.status === "error") {
    return (
      <NovaShell>
        <h1 className="text-2xl font-bold">Lien indisponible</h1>
        <p className="mt-3" style={muted}>
          {state.message}
        </p>
        <NovaButton href="novameet://login-callback">Ouvrir NovaMeet</NovaButton>
      </NovaShell>
    );
  }
  const c = copy[state.flow];
  return (
    <NovaShell>
      <h1 className="text-2xl font-bold">{c.title}</h1>
      <p className="mt-3" style={muted}>
        {c.body}
      </p>
      <NovaButton href={state.appUrl}>{c.button}</NovaButton>
      <p className="mt-4 text-xs" style={muted}>
        Tu peux fermer cette page en toute sécurité.
      </p>
    </NovaShell>
  );
}
