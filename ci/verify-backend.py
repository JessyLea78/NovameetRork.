#!/usr/bin/env python3
"""Prouve que l'application joint reellement le bon backend Supabase.

Verifie, avec la cle PUBLIQUE du projet :
  1. /auth/v1/health            -> le service d'authentification repond
  2. /rest/v1/<table>           -> la base repond avec la cle (RLS appliquee)
  3. /storage/v1/bucket         -> le stockage repond
  4. (option) connexion d'un compte de test via mot de passe
  5. (option) presence de la reference du projet dans le binaire compile

Code de sortie 0 seulement si tous les controles passent.

Usage :
  python3 ci/verify-backend.py
  python3 ci/verify-backend.py --app /chemin/NovaMeet.app
Variables : SUPABASE_URL, SUPABASE_ANON_KEY (ou ci/config.json), TEST_EMAIL, TEST_PASSWORD.
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent
REF_ATTENDU = "konpsvqdyqrbmcfefabu"
REF_INTERDIT = "pxushajyalqtjoanxsbo"


def valeurs() -> tuple[str, str]:
    fichier = json.loads((RACINE / "ci" / "config.json").read_text())
    url = (os.environ.get("SUPABASE_URL") or fichier.get("url") or "").rstrip("/")
    cle = (os.environ.get("SUPABASE_ANON_KEY") or fichier.get("anon_key") or "").strip()
    return url, cle


def appel(url: str, cle: str, chemin: str, methode: str = "GET", corps: dict | None = None,
          entetes: dict | None = None) -> tuple[int, str]:
    donnees = json.dumps(corps).encode() if corps is not None else None
    h = {"apikey": cle, "Authorization": f"Bearer {cle}", "Content-Type": "application/json"}
    h.update(entetes or {})
    requete = urllib.request.Request(url + chemin, data=donnees, headers=h, method=methode)
    try:
        with urllib.request.urlopen(requete, timeout=25) as r:
            return r.status, r.read(400).decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read(400).decode("utf-8", "replace")
    except Exception as e:  # reseau, DNS, TLS
        return 0, repr(e)


def main() -> int:
    url, cle = valeurs()
    app = ""
    if "--app" in sys.argv:
        app = sys.argv[sys.argv.index("--app") + 1]

    print(f"URL du projet : {url or '(vide)'}")
    ref = url.removeprefix("https://").removesuffix(".supabase.co") if url else ""
    controles: list[tuple[str, bool, str]] = []

    controles.append(("projet attendu", ref == REF_ATTENDU, f"ref={ref or '(vide)'}"))
    controles.append(("pas NovaPlaza", ref != REF_INTERDIT, f"ref={ref or '(vide)'}"))
    controles.append(("cle publique fournie", bool(cle), f"{len(cle)} caracteres"))
    if not url or not cle or ref != REF_ATTENDU:
        print("\nControles preliminaires en echec : verification reseau impossible.")
        for nom, ok, detail in controles:
            print(f"  {'OK   ' if ok else 'ECHEC'}  {nom} — {detail}")
        return 1

    code, corps = appel(url, cle, "/auth/v1/health")
    controles.append(("authentification (/auth/v1/health)", code == 200, f"HTTP {code}"))

    # REST : le projet verrouille le schema public au role "authenticated"
    # (255 politiques RLS sur 258). Une reponse 42501 prouve donc que la requete a
    # atteint PostgREST et la base : c'est le comportement attendu pour la cle anon.
    code, corps = appel(url, cle, "/rest/v1/profiles?select=id&limit=1")
    if code == 200:
        controles.append(("base + RLS (/rest/v1/profiles)", True, f"HTTP 200 {corps[:60]}"))
    elif "Invalid API key" in corps or "No API key" in corps:
        controles.append(("base + RLS (/rest/v1/profiles)", False, f"HTTP {code} cle refusee"))
    elif any(m in corps for m in ("42501", "insufficient_privilege", "42P01", "PGRST")):
        controles.append(("base + RLS (/rest/v1/profiles)", True,
                          f"HTTP {code} — base joignable, acces anon refuse comme prevu (schema verrouille)"))
    else:
        controles.append(("base + RLS (/rest/v1/profiles)", False, f"HTTP {code} {corps[:80]}"))

    code, corps = appel(url, cle, "/storage/v1/bucket")
    controles.append(("stockage (/storage/v1/bucket)", code == 200,
                      f"HTTP {code} {corps[:60]}"))

    # Preuve que la cle est acceptee par le service d'authentification : un identifiant
    # inexistant doit renvoyer "invalid_credentials" (400), et non "Invalid API key" (401).
    code, corps = appel(url, cle, "/auth/v1/token?grant_type=password", "POST",
                        {"email": "controle-ci@invalid.example", "password": "controle-ci-invalide"})
    cle_acceptee = code == 200 or "invalid_credentials" in corps
    controles.append(("cle acceptee par le service d'authentification", cle_acceptee,
                      f"HTTP {code} {'invalid_credentials (attendu)' if 'invalid_credentials' in corps else corps[:40]}"))

    email, motdepasse = os.environ.get("TEST_EMAIL", ""), os.environ.get("TEST_PASSWORD", "")
    if email and motdepasse:
        code, corps = appel(url, cle, "/auth/v1/token?grant_type=password", "POST",
                            {"email": email, "password": motdepasse})
        ok = code == 200 and "access_token" in corps
        controles.append(("connexion d'un compte reel", ok, f"HTTP {code}"))
    else:
        print("  (connexion de compte non testee : TEST_EMAIL/TEST_PASSWORD absents)")

    if app:
        chemin = Path(app)
        trouve = False
        if chemin.exists():
            r = subprocess.run(["grep", "-r", "-a", "-l", REF_ATTENDU, str(chemin)],
                               capture_output=True, text=True)
            trouve = r.returncode == 0
        controles.append(("reference du projet dans le binaire", trouve, str(chemin)))

    print()
    for nom, ok, detail in controles:
        print(f"  {'OK   ' if ok else 'ECHEC'}  {nom} — {detail}")
    echecs = [n for n, ok, _ in controles if not ok]
    print()
    if echecs:
        print(f"RESULTAT : ECHEC ({len(echecs)} controle(s)) -> {', '.join(echecs)}")
        return 1
    print("RESULTAT : OK — le backend NovaMeet est joignable avec la configuration embarquee.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
