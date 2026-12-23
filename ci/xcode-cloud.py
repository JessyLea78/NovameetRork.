#!/usr/bin/env python3
"""Pilote Xcode Cloud via l'API App Store Connect — depuis n'importe quelle machine, Linux compris.

Aucune compilation locale : Apple compile, signe et dépose sur TestFlight.
Ce script ne fait qu'appeler l'API officielle.

Utilisation
-----------
  # 1. Diagnostic (lecture seule, aucun effet de bord)
  ASC_KEY_ID=XXX ASC_ISSUER_ID=YYY ASC_KEY_PATH=~/AuthKey_XXX.p8 python3 ci/xcode-cloud.py

  # 2. Lancer un build (nécessite un produit Xcode Cloud déjà configuré une fois dans Xcode)
  ASC_KEY_ID=... ASC_ISSUER_ID=... ASC_KEY_PATH=... python3 ci/xcode-cloud.py --start

  # La clé peut aussi être fournie en contenu (ASC_KEY_P8) — c'est la forme utilisée
  # par les secrets GitHub ASC_API_KEY_P8 / ASC_KEY_ID / ASC_ISSUER_ID déjà présents.

Sécurité : la clé n'est jamais affichée ni écrite sur disque ; elle ne sort pas de la machine.
Refus explicite de toute action App Store : ce script ne peut pas soumettre une version.
"""
from __future__ import annotations

import argparse
import os
import subprocess
import sys
import time

try:
    import jwt
    import requests
except ImportError:
    sys.exit("Dépendances manquantes : pip install 'pyjwt[crypto]' requests")

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE_ID = "app.rork.vfshalqd7dzrrfyc7qzi1"


def token() -> str:
    kid = os.environ.get("ASC_KEY_ID", "").strip()
    iss = os.environ.get("ASC_ISSUER_ID", "").strip()
    key = os.environ.get("ASC_KEY_P8", "").strip()
    path = os.environ.get("ASC_KEY_PATH", "").strip()
    if not (kid and iss):
        sys.exit("ASC_KEY_ID et ASC_ISSUER_ID sont requis.")
    if not key and path:
        try:
            key = open(os.path.expanduser(path), encoding="utf-8").read()
        except OSError as exc:
            sys.exit(f"Clé illisible : {exc}")
    if not key:
        sys.exit("Aucune clé : fournir ASC_KEY_P8 (contenu) ou ASC_KEY_PATH (chemin du .p8).")
    return jwt.encode(
        {"iss": iss, "aud": "appstoreconnect-v1", "exp": int(time.time()) + 300},
        key,
        algorithm="ES256",
        headers={"kid": kid},
    )


def get(session: requests.Session, path: str, params: dict | None = None):
    r = session.get(f"{API}{path}", params=params or {}, timeout=30)
    if r.status_code == 401:
        raise RuntimeError("401 NOT_AUTHORIZED : clé invalide ou expirée")
    if r.status_code == 403:
        raise RuntimeError("403 FORBIDDEN : le rôle de la clé ne permet pas cette lecture")
    r.raise_for_status()
    return r.json()


def _essai(fn, defaut=None, etiquette=""):
    """Lecture tolérante : un rôle de clé limité ne doit pas interrompre le diagnostic."""
    try:
        return fn()
    except SystemExit:
        raise
    except Exception as exc:  # 403, 404, réseau
        print(f"      {etiquette}indisponible : {str(exc).splitlines()[0][:120]}")
        return defaut


def etat_builds(session: requests.Session, app_id: str, corriger: bool = False) -> int:
    """État réel des dernières livraisons côté Apple (traitement, conformité, groupes)."""
    champs = ("version,uploadedDate,expirationDate,expired,minOsVersion,"
              "processingState,usesNonExemptEncryption")
    builds = get(session, "/builds", {
        "filter[app]": app_id, "sort": "-uploadedDate", "limit": 5,
        "fields[builds]": champs,
    })["data"]
    print(f"2) dernières livraisons pour l'app {app_id} : {len(builds)}")
    for b in builds:
        a = b["attributes"]
        print(f"   build {a.get('version')} — traitement={a.get('processingState')} "
              f"envoyé={a.get('uploadedDate')} expire={str(a.get('expirationDate'))[:10]} "
              f"expiré={a.get('expired')}")
        print(f"      conformité export (usesNonExemptEncryption) = "
              f"{a.get('usesNonExemptEncryption')!r}")
        detail = _essai(lambda b=b: get(session, f"/builds/{b['id']}/buildBetaDetail"),
                        etiquette="détail TestFlight ")
        if detail:
            d = detail["data"]["attributes"]
            print(f"      TestFlight interne = {d.get('internalBuildState')} | "
                  f"externe = {d.get('externalBuildState')}")
        groupes = _essai(lambda b=b: get(session, f"/builds/{b['id']}/betaGroups"),
                         etiquette="groupes affectés ")
        if groupes is not None:
            print(f"      groupes affectés = "
                  f"{[g['attributes'].get('name') for g in groupes['data']] or 'aucun'}")
        sub = _essai(lambda b=b: get(session, f"/builds/{b['id']}/betaAppReviewSubmission"),
                     etiquette="revue bêta externe ")
        if sub and sub.get("data"):
            print(f"      revue bêta externe = {sub['data']['attributes'].get('betaReviewState')}")
        if corriger and a.get("usesNonExemptEncryption") is None:
            r = session.patch(f"{API}/builds/{b['id']}", json={"data": {
                "type": "builds", "id": b["id"],
                "attributes": {"usesNonExemptEncryption": False}}}, timeout=30)
            print(f"      conformité : réponse envoyée (HTTP {r.status_code})")
    groupes_app = _essai(lambda: get(session, "/betaGroups", {"filter[app]": app_id, "limit": 20}),
                         etiquette="groupes bêta de l'app ")
    if groupes_app is not None:
        print(f"   groupes bêta existants : "
              f"{[g['attributes'].get('name') for g in groupes_app['data']] or 'aucun'}")
    return 0


def toutes_les_apps(session: requests.Session) -> None:
    """Toutes les applications du compte : deux « NovaMeet » expliquent une absence."""
    try:
        apps = get(session, "/apps", {"limit": 50, "fields[apps]": "name,bundleId,sku"})["data"]
    except Exception as exc:
        print(f"   liste des applications indisponible : {str(exc)[:120]}")
        return
    print(f"   applications du compte : {len(apps)}")
    for a in apps:
        attrs = a["attributes"]
        print(f"   • {attrs.get('name')} — {attrs.get('bundleId')} — id {a['id']} "
              f"— sku {attrs.get('sku')}")
        dernier = _essai(lambda a=a: get(session, "/builds", {
            "filter[app]": a["id"], "sort": "-uploadedDate", "limit": 1,
            "fields[builds]": "version,processingState"}), etiquette="builds ")
        if dernier and dernier["data"]:
            b = dernier["data"][0]["attributes"]
            print(f"     dernier build : {b.get('version')} ({b.get('processingState')})")
        else:
            print("     dernier build : aucun")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--start", action="store_true", help="démarrer un build (sinon diagnostic seul)")
    ap.add_argument("--branch", default="coordination/arena-handoff")
    ap.add_argument("--builds", action="store_true",
                    help="état TestFlight des dernières livraisons (lecture seule)")
    ap.add_argument("--fix-compliance", action="store_true",
                    help="répond à la question de conformité à l'export si elle manque")
    args = ap.parse_args()

    session = requests.Session()
    session.headers["Authorization"] = f"Bearer {token()}"

    if args.builds:
        print("1) Application App Store Connect")
        apps = get(session, "/apps", {"filter[bundleId]": BUNDLE_ID,
                                      "fields[apps]": "name,bundleId,sku"})["data"]
        if not apps:
            sys.exit(f"aucune application pour {BUNDLE_ID}")
        app = apps[0]
        print(f"   {app['attributes'].get('name')} — id {app['id']} — sku {app['attributes'].get('sku')}")
        return etat_builds(session, app["id"], corriger=args.fix_compliance)

    print("1) Application App Store Connect")
    apps = get(session, "/apps", {"filter[bundleId]": BUNDLE_ID, "fields[apps]": "name,bundleId"})["data"]
    if not apps:
        print(f"   ✗ aucune app avec le bundle {BUNDLE_ID} — la clé n'a pas accès à ce compte.")
        return 2
    app = apps[0]
    print(f"   ✓ {app['attributes']['name']}  id={app['id']}")

    # État réel des livraisons TestFlight : c'est ce qui explique qu'un build envoyé
    # avec succès puisse ne pas apparaître dans App Store Connect → TestFlight.
    toutes_les_apps(session)
    try:
        etat_builds(session, app["id"], corriger=args.fix_compliance)
    except Exception as exc:  # un diagnostic ne doit jamais interrompre le reste
        print(f"   état des livraisons indisponible : {exc}")

    # Préparation du retrait de la fiche parasite (simulation : rien n'est supprimé).
    print("3) Préparation du retrait de la fiche parasite")
    try:
        subprocess.run([sys.executable, "ci/retirer-application.py"], check=False)
    except Exception as exc:
        print(f"   simulation indisponible : {str(exc)[:120]}")

    print("4) Produits Xcode Cloud")
    products = get(session, "/ciProducts", {"limit": 50})["data"]
    if not products:
        print("   ✗ AUCUN produit Xcode Cloud.")
        print("     Un produit naît uniquement de l'onboarding dans Xcode (Cloud → Get Started).")
        print("     L'API ne peut pas en créer : elle ne peut que lire/supprimer/éditer.")
        print("     → verrou : un Mac avec Xcode 15+, une seule fois (~10 min).")
        return 3
    for p in products:
        print(f"   ✓ {p['attributes'].get('name')}  id={p['id']}")

    print("3) Workflows")
    target = None
    for p in products:
        wfs = get(session, f"/ciProducts/{p['id']}/workflows", {"limit": 50})["data"]
        for w in wfs:
            a = w["attributes"]
            print(f"   • {a.get('name')}  id={w['id']}  actif={a.get('isEnabled')}")
            archive = [x for x in a.get("actions", []) if x.get("actionType") == "ARCHIVE"]
            if archive:
                target = target or w
    if not target:
        print("   ✗ aucun workflow avec action Archive → rien à lancer.")
        return 3

    print(f"\nWorkflow retenu : {target['attributes'].get('name')} ({target['id']})")
    print("   Rappel : l'archive Xcode Cloud doit être réglée sur « TestFlight (Internal Testing Only) »,")
    print("   avec la post-action « TestFlight Internal Testing » sur ton groupe interne.")
    print("   → dépôt TestFlight, aucune revue bêta, aucune soumission App Store.\n")

    if not args.start:
        print("Diagnostic terminé. Rien n'a été lancé (ajoute --start pour lancer).")
        return 0

    print(f"4) Démarrage d'un build sur la branche {args.branch} …")
    body = {"data": {"type": "ciBuildRuns", "relationships": {
        "workflow": {"data": {"type": "ciWorkflows", "id": target["id"]}}}}}
    r = session.post(f"{API}/ciBuildRuns", json=body, timeout=30)
    if r.status_code not in (200, 201):
        print(f"   ✗ HTTP {r.status_code} : {r.text[:300]}")
        return 4
    run = r.json()["data"]
    print(f"   ✓ build run {run['id']} créé")
    print("   Suivi : App Store Connect → app → Xcode Cloud → Builds.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
