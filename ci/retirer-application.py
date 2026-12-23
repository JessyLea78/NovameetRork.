#!/usr/bin/env python3
"""Prépare le retrait d'une application App Store Connect — sans rien supprimer par défaut.

Cible désignée : la fiche parasite « NovaMeet » (bundle com.zola.novameet, id 6798668163).
L'application officielle NovaMeet Rork (app.rork.vfshalqd7dzrrfyc7qzi1, id 6832345986)
est explicitement protégée : ce script refuse de la supprimer, quoi qu'on lui demande.

  python3 ci/retirer-application.py                  # simulation : montre ce qui serait fait
  python3 ci/retirer-application.py --confirmer      # supprime réellement (irréversible)

La suppression n'est possible que si l'app n'a pas de version en ligne. Sinon, Apple
impose d'abord le retrait de la vente ; le script s'arrête et l'explique.
"""
from __future__ import annotations

import argparse
import os
import sys
import time

try:
    import jwt
    import requests
except ImportError:
    sys.exit("Dépendances manquantes : pip install 'pyjwt[crypto]' requests")

API = "https://api.appstoreconnect.apple.com/v1"
APP_A_RETIRER = "6798668163"                     # NovaMeet (fiche parasite)
BUNDLE_A_RETIRER = "com.zola.novameet"
APP_PROTEGEE = "6832345986"                      # NovaMeet Rork — jamais supprimée
BUNDLE_PROTEGE = "app.rork.vfshalqd7dzrrfyc7qzi1"


def session() -> requests.Session:
    kid = os.environ["ASC_KEY_ID"].strip()
    iss = os.environ["ASC_ISSUER_ID"].strip()
    cle = (os.environ.get("ASC_API_KEY_P8") or os.environ.get("ASC_KEY_P8") or "").strip()
    chemin = os.environ.get("ASC_KEY_PATH", "").strip()
    if not cle and chemin:
        cle = open(os.path.expanduser(chemin), encoding="utf-8").read()
    s = requests.Session()
    s.headers["Authorization"] = "Bearer " + jwt.encode(
        {"iss": iss, "aud": "appstoreconnect-v1", "exp": int(time.time()) + 300},
        cle, algorithm="ES256", headers={"kid": kid})
    return s


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--confirmer", action="store_true", help="supprimer réellement")
    args = ap.parse_args()

    if APP_A_RETIRER == APP_PROTEGEE or BUNDLE_A_RETIRER == BUNDLE_PROTEGE:
        sys.exit("REFUS : la cible désignée est l'application protégée.")

    s = session()
    app = s.get(f"{API}/apps/{APP_A_RETIRER}", timeout=30).json()["data"]
    attrs = app["attributes"]
    print(f"fiche visée   : {attrs.get('name')} — {attrs.get('bundleId')} — id {app['id']}")
    if attrs.get("bundleId") != BUNDLE_A_RETIRER:
        sys.exit(f"REFUS : le bundle de cette fiche ({attrs.get('bundleId')}) n'est pas "
                 f"{BUNDLE_A_RETIRER} — rien n'est supprimé.")

    protegee = s.get(f"{API}/apps/{APP_PROTEGEE}", timeout=30).json()["data"]
    print(f"fiche gardée  : {protegee['attributes'].get('name')} — "
          f"{protegee['attributes'].get('bundleId')} — id {protegee['id']} (jamais touchée)")

    versions = s.get(f"{API}/apps/{APP_A_RETIRER}/appStoreVersions",
                     params={"limit": 20}, timeout=30).json()["data"]
    en_ligne = [v["attributes"].get("appStoreState") for v in versions
                if v["attributes"].get("appStoreState") in
                ("READY_FOR_SALE", "READY_FOR_DISTRIBUTION", "IN_REVIEW", "WAITING_FOR_REVIEW")]
    print(f"versions       : {[v['attributes'].get('versionString') for v in versions] or 'aucune'}")
    print(f"en ligne/revue : {en_ligne or 'aucune'}")
    builds = s.get(f"{API}/builds", params={"filter[app]": APP_A_RETIRER, "limit": 5,
                                            "fields[builds]": "version,processingState"},
                   timeout=30).json()["data"]
    print(f"builds         : {[b['attributes'].get('version') for b in builds] or 'aucun'}")

    if not args.confirmer:
        print("\nSIMULATION : rien n'a été supprimé.")
        print("Pour supprimer réellement : python3 ci/retirer-application.py --confirmer")
        if en_ligne:
            print("Attention : l'app est en ligne ou en revue — Apple exigera d'abord "
                  "un retrait de la vente.")
        return 0

    r = s.delete(f"{API}/apps/{APP_A_RETIRER}", timeout=60)
    print(f"suppression : HTTP {r.status_code}")
    if r.status_code >= 400:
        print(r.text[:600])
        return 1
    print("fiche parasite supprimée. NovaMeet Rork est intacte.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
