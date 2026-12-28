#!/usr/bin/env python3
"""Genere Config.swift depuis la configuration publique versionnee NovaMeet.

Par defaut, le projet cible est celui de ci/config.json. Les variables d'environnement
ne peuvent remplacer les valeurs versionnees que si SUPABASE_ALLOW_ENV_OVERRIDE=1.
Garde-fous : allowlist stricte production/secours, NovaPlaza interdit, cles secretes refusees.
"""
from __future__ import annotations

import base64
import json
import os
import sys
from pathlib import Path
from urllib.parse import urlsplit

RACINE = Path(__file__).resolve().parent.parent
CONFIG_JSON = RACINE / "ci" / "config.json"
CONFIG_SWIFT = RACINE / "ios-novameet" / "NovaMeet" / "Config.swift"

REF_PRODUCTION = "konpsvqdyqrbmcfefabu"
REF_SECOURS = "uarvcwrvizinkmgosgqr"
REF_INTERDIT = "pxushajyalqtjoanxsbo"
REFS_AUTORISES = {REF_PRODUCTION, REF_SECOURS}


def journal(msg: str) -> None:
    print(msg, flush=True)


def role_de_la_cle(cle: str) -> str:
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


def lire_valeurs() -> tuple[str, str, str, str, str]:
    fichier = json.loads(CONFIG_JSON.read_text()) if CONFIG_JSON.exists() else {}
    autoriser_env = os.environ.get("SUPABASE_ALLOW_ENV_OVERRIDE") == "1"
    if autoriser_env:
        url = (os.environ.get("SUPABASE_URL") or fichier.get("url") or "").strip()
        cle = (os.environ.get("SUPABASE_ANON_KEY") or fichier.get("anon_key") or "").strip()
    else:
        url = (fichier.get("url") or "").strip()
        cle = (fichier.get("anon_key") or "").strip()
    toolkit_url = (os.environ.get("TOOLKIT_URL") or fichier.get("toolkit_url") or "https://toolkit.rork.com").strip()
    toolkit_key = (os.environ.get("RORK_TOOLKIT_SECRET_KEY") or fichier.get("toolkit_secret_key") or "").strip()
    return url, cle, toolkit_url, toolkit_key, (fichier.get("project_ref") or "").strip()


def valider(url: str, cle: str, expected_ref: str = "") -> list[str]:
    erreurs: list[str] = []
    ref = ""
    if not url:
        erreurs.append("SUPABASE_URL absente")
    else:
        parsed = urlsplit(url)
        host = parsed.hostname or ""
        if parsed.scheme != "https" or parsed.username or parsed.password or parsed.port or parsed.path not in ("", "/") or parsed.query or parsed.fragment or not host.endswith(".supabase.co"):
            erreurs.append("SUPABASE_URL invalide : format HTTPS Supabase attendu")
        else:
            ref = host.removesuffix(".supabase.co")
            if ref == REF_INTERDIT:
                erreurs.append("SUPABASE_URL pointe vers NovaPlaza : interdit")
            elif ref not in REFS_AUTORISES:
                erreurs.append("SUPABASE_URL pointe vers un projet non autorise")
            elif host != f"{ref}.supabase.co":
                erreurs.append("hote Supabase inattendu")
            if expected_ref and ref != expected_ref:
                erreurs.append("project_ref ne correspond pas a SUPABASE_URL")

    if expected_ref and expected_ref not in REFS_AUTORISES:
        erreurs.append("project_ref absent ou non autorise dans ci/config.json")
    if not cle:
        erreurs.append("SUPABASE_ANON_KEY absente (cle publishable/anon)")
    else:
        role = role_de_la_cle(cle)
        if role in ("secret", "service_role"):
            erreurs.append("cle secrete interdite dans l'application")
        elif role not in ("publishable", "anon"):
            erreurs.append("cle non reconnue : cle publishable/anon requise")
    return erreurs


def ecrire_config(url: str, cle: str, toolkit_url: str, toolkit_key: str) -> None:
    ref = urlsplit(url).hostname.removesuffix(".supabase.co")
    contenu = f'''// Config.swift - genere par ci/setup-config.py.
//
// Seules des valeurs publiques Supabase sont embarquees dans l'application.
// Le projet cible est selectionne explicitement dans ci/config.json.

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
    actuel = json.loads(CONFIG_JSON.read_text()) if CONFIG_JSON.exists() else {}
    ref = urlsplit(url).hostname.removesuffix(".supabase.co")
    actuel.update({"project_ref": ref, "url": url, "anon_key": cle,
                   "toolkit_url": toolkit_url, "toolkit_secret_key": toolkit_key})
    CONFIG_JSON.write_text(json.dumps(actuel, indent=2, ensure_ascii=False) + "\n")


def mode_set(argv: list[str]) -> int:
    def arg(nom: str) -> str:
        return argv[argv.index(nom) + 1].strip() if nom in argv else ""
    url = arg("--url").rstrip("/")
    cle = arg("--key")
    if not url or not cle:
        journal("usage : setup-config.py --set --url https://<ref>.supabase.co --key <publishable>")
        return 2
    erreurs = valider(url, cle)
    if erreurs:
        for e in erreurs:
            journal(f"  REFUS  {e}")
        return 1
    ecrire_config_json(url, cle, "https://toolkit.rork.com", "")
    ecrire_config(url, cle, "https://toolkit.rork.com", "")
    journal("  OK     configuration publique ecrite (valeurs sensibles masquees)")
    return 0


def main() -> int:
    if "--set" in sys.argv:
        return mode_set(sys.argv)
    url, cle, toolkit_url, toolkit_key, expected_ref = lire_valeurs()
    erreurs = valider(url, cle, expected_ref)
    if erreurs:
        for e in erreurs:
            journal(f"  ECHEC  {e}")
        journal("Config.swift inchange : la compilation doit s'arreter ici.")
        return 1
    if "--check" in sys.argv:
        journal("  OK     configuration valide (aucune ecriture)")
        return 0
    ecrire_config(url, cle, toolkit_url, toolkit_key)
    journal("  OK     Config.swift genere (cle non affichee)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
