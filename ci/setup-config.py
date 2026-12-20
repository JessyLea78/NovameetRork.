#!/usr/bin/env python3
"""Ecrit ios-novameet/NovaMeet/Config.swift avec les identifiants PUBLICS du vrai projet NovaMeet.

Source des valeurs, par ordre de priorite :
  1. variables d'environnement SUPABASE_URL / SUPABASE_ANON_KEY (secrets GitHub) ;
  2. ci/config.json (valeurs publiques versionnees).

Garde-fous : refuse une cle secrete, refuse le projet NovaPlaza, refuse un projet inconnu,
et echoue si une valeur manque : la CI ne doit jamais produire une app muette (.misconfigured).

Usage : python3 ci/setup-config.py [--check]   (--check n'ecrit rien, valide seulement)
"""
from __future__ import annotations

import base64
import json
import os
import sys
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent
CONFIG_JSON = RACINE / "ci" / "config.json"
CONFIG_SWIFT = RACINE / "ios-novameet" / "NovaMeet" / "Config.swift"

REF_ATTENDU = "konpsvqdyqrbmcfefabu"          # NovaMeet (organisation NovaMeet V2)
REF_INTERDIT = "pxushajyalqtjoanxsbo"         # NovaPlaza : ne jamais s'y connecter


def journal(msg: str) -> None:
    print(msg, flush=True)


def role_de_la_cle(cle: str) -> str:
    """Role porte par une cle JWT legacy (anon / service_role) ; vide pour une cle sb_publishable_."""
    if cle.startswith("sb_publishable_"):
        return "publishable"
    if cle.startswith("sb_secret_"):
        return "secret"
    parties = cle.split(".")
    if len(parties) != 3:
        return ""
    try:
        charge = parties[1] + "=" * (-len(parties[1]) % 4)
        return json.loads(base64.urlsafe_b64decode(charge)).get("role", "")
    except Exception:
        return ""


def lire_valeurs() -> tuple[str, str, str, str]:
    fichier = json.loads(CONFIG_JSON.read_text()) if CONFIG_JSON.exists() else {}
    url = (os.environ.get("SUPABASE_URL") or fichier.get("url") or "").strip()
    cle = (os.environ.get("SUPABASE_ANON_KEY") or fichier.get("anon_key") or "").strip()
    toolkit_url = (os.environ.get("TOOLKIT_URL") or fichier.get("toolkit_url") or "https://toolkit.rork.com").strip()
    toolkit_key = (os.environ.get("RORK_TOOLKIT_SECRET_KEY") or fichier.get("toolkit_secret_key") or "").strip()
    return url, cle, toolkit_url, toolkit_key


def valider(url: str, cle: str) -> list[str]:
    erreurs: list[str] = []
    if not url:
        erreurs.append("SUPABASE_URL absente")
    elif not url.startswith("https://") or not url.endswith(".supabase.co"):
        erreurs.append(f"SUPABASE_URL inattendue : {url}")
    else:
        ref = url.removeprefix("https://").removesuffix(".supabase.co")
        if ref == REF_INTERDIT:
            erreurs.append("SUPABASE_URL pointe vers NovaPlaza : interdit")
        elif ref != REF_ATTENDU:
            erreurs.append(f"SUPABASE_URL pointe vers {ref}, attendu {REF_ATTENDU}")

    if not cle:
        erreurs.append("SUPABASE_ANON_KEY absente (cle publishable/anon du projet NovaMeet)")
    else:
        role = role_de_la_cle(cle)
        if role in ("secret", "service_role"):
            erreurs.append(f"la cle fournie est une cle secrete (role={role}) : interdit dans l'app")
        elif role not in ("publishable", "anon"):
            erreurs.append("la cle fournie n'est ni une cle publishable/anon valide ni un JWT anon")
    return erreurs


def ecrire_config(url: str, cle: str, toolkit_url: str, toolkit_key: str) -> None:
    contenu = f'''// Config.swift - ecrit par ci/setup-config.py a la compilation.
//
// Seules des valeurs PUBLIQUES sont presentes ici : l'URL du projet et la cle publishable/anon.
// Elles sont destinees a etre embarquees dans l'application. Aucune cle secrete (service_role,
// sb_secret_) ne doit jamais figurer dans ce fichier : Supa.swift refuse de demarrer si c'en est une.
//
// Projet : NovaMeet / {url.split("//")[-1].split(".")[0]} (organisation NovaMeet V2).

import Foundation

enum Config {{
    nonisolated static let EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY = "{toolkit_key}"
    nonisolated static let EXPO_PUBLIC_SUPABASE_ANON_KEY = "{cle}"
    nonisolated static let EXPO_PUBLIC_SUPABASE_URL = "{url}"
    nonisolated static let EXPO_PUBLIC_TOOLKIT_URL = "{toolkit_url}"

    nonisolated static let allValues: [String: String] = [
        "EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY": EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY,
        "EXPO_PUBLIC_SUPABASE_ANON_KEY": EXPO_PUBLIC_SUPABASE_ANON_KEY,
        "EXPO_PUBLIC_SUPABASE_URL": EXPO_PUBLIC_SUPABASE_URL,
        "EXPO_PUBLIC_TOOLKIT_URL": EXPO_PUBLIC_TOOLKIT_URL,
    ]
}}
'''
    CONFIG_SWIFT.write_text(contenu)


def ecrire_config_json(url: str, cle: str, toolkit_url: str, toolkit_key: str) -> None:
    """Met a jour ci/config.json sans toucher aux autres champs ni au reste du depot."""
    actuel = json.loads(CONFIG_JSON.read_text()) if CONFIG_JSON.exists() else {}
    actuel.update({"project_ref": url.removeprefix("https://").removesuffix(".supabase.co"),
                   "url": url, "anon_key": cle,
                   "toolkit_url": toolkit_url, "toolkit_secret_key": toolkit_key})
    CONFIG_JSON.write_text(json.dumps(actuel, indent=2, ensure_ascii=False) + "\n")


def mode_set(argv: list[str]) -> int:
    def arg(nom: str) -> str:
        return argv[argv.index(nom) + 1].strip() if nom in argv else ""

    url = arg("--url").rstrip("/")
    cle = arg("--key")
    if not url or not cle:
        journal("usage : setup-config.py --set --url https://<ref>.supabase.co --key sb_publishable_...")
        return 2
    erreurs = valider(url, cle)
    if erreurs:
        for e in erreurs:
            journal(f"  REFUS  {e}")
        return 1
    journal(f"projet : {url}")
    journal(f"cle    : {cle[:18]}… ({len(cle)} caracteres, role {role_de_la_cle(cle)})")
    ecrire_config_json(url, cle, "https://toolkit.rork.com", "")
    ecrire_config(url, cle, "https://toolkit.rork.com", "")
    journal("  OK     ci/config.json et ios-novameet/NovaMeet/Config.swift ecrits")
    return 0


def main() -> int:
    if "--set" in sys.argv:
        return mode_set(sys.argv)
    url, cle, toolkit_url, toolkit_key = lire_valeurs()
    journal(f"projet vise : {url or '(vide)'}")
    journal(f"cle publique : {'presente (' + cle[:18] + '…)' if cle else 'ABSENTE'}")
    erreurs = valider(url, cle)
    if erreurs:
        for e in erreurs:
            journal(f"  ECHEC  {e}")
        journal("Config.swift inchange : la compilation doit s'arreter ici.")
        return 1
    if "--check" in sys.argv:
        journal("  OK     configuration valide (aucune ecriture)")
        return 0
    ecrire_config(url, cle, toolkit_url, toolkit_key)
    journal(f"  OK     {CONFIG_SWIFT.relative_to(RACINE)} ecrit")
    return 0


if __name__ == "__main__":
    sys.exit(main())
