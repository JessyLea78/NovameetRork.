#!/usr/bin/env python3
"""Affecte à un groupe de testeurs INTERNES la build qui vient d'être déposée sur App Store Connect.

Aucune soumission App Store, aucune revue bêta : on ne fait qu'ajouter une build déjà
téléversée à un groupe interne (`isInternalGroup == true`).

Variables attendues : ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (contenu) ou ASC_KEY_PATH,
BUILD_NUMBER (numéro de build), et optionnellement INTERNAL_GROUP_NAME, BUNDLE_ID.

Codes de sortie : 0 = affectée ou déjà affectée ; 1 = impossible (message explicite) ;
3 = build jamais devenue VALID dans le délai (dépôt réussi malgré tout).
"""
from __future__ import annotations

import os
import sys
import time

import jwt
import requests

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE = os.environ.get("BUNDLE_ID", "app.rork.vfshalqd7dzrrfyc7qzi1")
BUILD_NUMBER = os.environ.get("BUILD_NUMBER", "").strip()
GROUP_NAME = os.environ.get("INTERNAL_GROUP_NAME", "").strip()
WAIT_MIN = int(os.environ.get("PROCESSING_WAIT_MINUTES", "40"))


def session() -> requests.Session:
    kid = os.environ.get("ASC_KEY_ID", "").strip()
    iss = os.environ.get("ASC_ISSUER_ID", "").strip()
    key = os.environ.get("ASC_KEY_P8", "").strip()
    path = os.environ.get("ASC_KEY_PATH", "").strip()
    if not (kid and iss):
        sys.exit("ASC_KEY_ID / ASC_ISSUER_ID manquants")
    if not key and path:
        key = open(os.path.expanduser(path), encoding="utf-8").read()
    token = jwt.encode({"iss": iss, "aud": "appstoreconnect-v1", "exp": int(time.time()) + 600},
                       key, algorithm="ES256", headers={"kid": kid})
    s = requests.Session()
    s.headers["Authorization"] = f"Bearer {token}"
    return s


def main() -> int:
    if not BUILD_NUMBER:
        print("BUILD_NUMBER absent : étape ignorée.")
        return 1
    s = session()

    apps = s.get(f"{API}/apps", params={"filter[bundleId]": BUNDLE}, timeout=30).json().get("data", [])
    if not apps:
        print(f"Aucune app pour {BUNDLE} : la clé n'a pas accès à ce compte.")
        return 1
    app_id = apps[0]["id"]

    groups = s.get(f"{API}/betaGroups",
                   params={"filter[app]": app_id, "fields[betaGroups]": "name,isInternalGroup",
                           "limit": 50}, timeout=30).json().get("data", [])
    internal = [g for g in groups if g["attributes"].get("isInternalGroup")]
    if GROUP_NAME:
        internal = [g for g in internal if g["attributes"].get("name") == GROUP_NAME]
    if not internal:
        noms = ", ".join(g["attributes"].get("name", "?") for g in groups) or "aucun groupe"
        print(f"Aucun groupe interne correspondant (groupes vus : {noms}).")
        return 1
    group = internal[0]
    print(f"Groupe interne : {group['attributes']['name']} ({group['id']})")

    print(f"Attente de la build {BUILD_NUMBER} (VALIDE) — jusqu'à {WAIT_MIN} min…")
    deadline = time.time() + WAIT_MIN * 60
    build = None
    while time.time() < deadline:
        data = s.get(f"{API}/builds",
                     params={"filter[app]": app_id, "filter[version]": BUILD_NUMBER,
                             "fields[builds]": "version,processingState,expired", "limit": 5},
                     timeout=30).json().get("data", [])
        if data:
            b = data[0]
            state = b["attributes"].get("processingState")
            print(f"  build {b['attributes'].get('version')} : {state}")
            if state == "VALID":
                build = b
                break
            if state in ("INVALID", "FAILED"):
                print("Apple a rejeté la build (état INVALID/FAILED).")
                return 1
        time.sleep(60)
    if not build:
        print(f"Build pas encore VALIDE après {WAIT_MIN} min : dépôt effectué, affectation à refaire.")
        return 3

    r = s.post(f"{API}/betaGroups/{group['id']}/relationships/builds",
               json={"data": [{"type": "builds", "id": build["id"]}]}, timeout=30)
    if r.status_code in (200, 201, 204):
        print(f"✓ Build {BUILD_NUMBER} affectée au groupe interne « {group['attributes']['name']} ».")
        return 0
    print(f"Affectation refusée : HTTP {r.status_code} {r.text[:200]}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
