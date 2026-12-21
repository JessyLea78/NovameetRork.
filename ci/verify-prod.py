#!/usr/bin/env python3
"""Contrôles de production APRÈS application des migrations 45 et 48 (lecture seule).

N'utilise que la clé publique du client (aucun privilège, aucun secret affiché).
Chaque contrôle donne PASS/FAIL avec la preuve HTTP brute.

Usage : python3 ci/verify-prod.py [--json]
"""
from __future__ import annotations

import json
import sys
import urllib.error
import urllib.request
from pathlib import Path

CONFIG = json.loads((Path(__file__).resolve().parent / "config.json").read_text())
BASE = CONFIG["url"].rstrip("/") + "/rest/v1"
KEY = CONFIG.get("anon_key") or CONFIG.get("publishable_key")


def appel(chemin: str) -> tuple[int, str, str]:
    req = urllib.request.Request(f"{BASE}{chemin}", headers={
        "apikey": KEY, "Authorization": f"Bearer {KEY}", "Accept": "application/json",
    })
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.status, "", r.read(400).decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read(400).decode("utf-8", "replace"), ""
    except Exception as e:  # réseau
        return 0, str(e), ""


def existe_table(nom: str) -> tuple[bool, str]:
    code, corps, _ = appel(f"/{nom}?select=*&limit=1")
    # 404 PGRST205/PGRST204 = table absente ; 200 = présente (même vide) ; 401/403 = présente mais fermée (RLS)
    return code in (200, 401, 403), f"{code} {corps[:90]}"


def existe_colonne(table: str, colonne: str) -> tuple[bool, str]:
    code, corps, _ = appel(f"/{table}?select={colonne}&limit=1")
    return code in (200, 401, 403), f"{code} {corps[:90]}"


def rpc_anonyme_refusee(nom: str) -> tuple[bool, str]:
    code, corps, _ = appel(f"/rpc/{nom}")
    return code in (401, 403, 404) and '"members"' not in corps, f"{code} {corps[:90]}"


CONTROLES = [
    ("migration 48 : story_replies présente", lambda: existe_table("story_replies")),
    ("migration 48 : founder_invitations.invited_user_id", lambda: existe_colonne("founder_invitations", "invited_user_id")),
    ("migration 48 : profiles.show_last_seen", lambda: existe_colonne("profiles", "show_last_seen")),
    ("migration 48 : profiles.show_online_status", lambda: existe_colonne("profiles", "show_online_status")),
    ("migration 48 : posts.thumb_url", lambda: existe_colonne("posts", "thumb_url")),
    ("migration 48 : stories.thumb_url", lambda: existe_colonne("stories", "thumb_url")),
    ("migration 48 : owner_recovery_codes", lambda: existe_table("owner_recovery_codes")),
    ("migration 48 : founder_overview refusée en anonyme", lambda: rpc_anonyme_refusee("founder_overview")),
    ("sécurité : assert_owner existe et refuse l'anonyme", lambda: (lambda c, b: (c == 401 and "42501" in b, f"{c} {b[:90]}"))(*appel("/rpc/assert_owner")[:2])),
]

resultats, ok_total = [], 0
for nom, fn in CONTROLES:
    try:
        ok, preuve = fn()
    except Exception as e:
        ok, preuve = False, f"erreur : {e}"
    ok_total += bool(ok)
    resultats.append({"controle": nom, "ok": bool(ok), "preuve": preuve})
    print(f"{'PASS' if ok else 'FAIL'}  {nom:52} {preuve}")

print(f"\nRésultat : {ok_total} PASS / {len(CONTROLES) - ok_total} FAIL")
if "--json" in sys.argv:
    print(json.dumps(resultats, ensure_ascii=False, indent=2))
sys.exit(0 if ok_total == len(CONTROLES) else 1)
