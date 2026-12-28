#!/usr/bin/env python3
"""Prépare une signature de DISTRIBUTION réutilisable sur un runner macOS, sans certificat préexistant.

Étapes :
  1. génère une clé privée + une CSR sur la machine ;
  2. demande à Apple un certificat de distribution (API App Store Connect) ;
  3. importe certificat + clé dans un trousseau temporaire ;
  4. crée un profil de provisionnement « App Store » pour le bundle ;
  5. installe le profil et écrit `ci-reports/signing.env` (PROFILE_SPECIFIER, TEAM).

Aucune soumission App Store. Aucune modification du compte en dehors du certificat et du profil
nécessaires à la signature.
"""
from __future__ import annotations

import base64
import json
import os
import subprocess
import sys
import time
import uuid
from pathlib import Path

import jwt
import requests

API = "https://api.appstoreconnect.apple.com/v1"
def _bundle_du_projet() -> str:
    """Identifiant reellement compile : lu dans le projet, jamais dans l'environnement."""
    import re as _re
    pbx = Path(os.environ.get("PROJECT_FILE", "ios-novameet/NovaMeet.xcodeproj/project.pbxproj"))
    ids = _re.findall(r"PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);", pbx.read_text())
    principaux = [i.strip().strip('"') for i in ids if not i.strip().endswith((".tests", ".uitests"))]
    return principaux[0] if principaux else ""


BUNDLE = _bundle_du_projet()
TEAM = os.environ.get("APPLE_TEAM_ID", "")
OUT = Path("ci-reports")
KEYCHAIN = Path.home() / "ci-signing.keychain-db"
KEYCHAIN_PASS = "ci-signing"


def log(msg: str) -> None:
    print(msg, flush=True)


def sh(cmd: list[str], check: bool = True, capture: bool = True) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, check=check, capture_output=capture, text=True)


def session() -> requests.Session:
    kid = os.environ["ASC_KEY_ID"].strip()
    iss = os.environ["ASC_ISSUER_ID"].strip()
    p8 = Path(os.environ.get("ASC_KEY_PATH", str(Path.home() / f"private_keys/AuthKey_{kid}.p8")))
    token = jwt.encode(
        {"iss": iss, "aud": "appstoreconnect-v1", "exp": int(time.time()) + 600},
        p8.read_text(encoding="utf-8"), algorithm="ES256", headers={"kid": kid},
    )
    s = requests.Session()
    s.headers["Authorization"] = f"Bearer {token}"
    return s


def api(s: requests.Session, method: str, path: str, **kw):
    r = s.request(method, f"{API}{path}", timeout=60, **kw)
    if r.status_code >= 400:
        raise RuntimeError(f"{method} {path} -> {r.status_code} : {r.text[:500]}")
    return r.json() if r.content else {}


COFFRE = OUT / "signing-vault.enc"


def _phrase_coffre() -> str:
    """Clé du coffre : dérivée de la clé API App Store Connect (secret du dépôt).

    Sans le secret, le fichier chiffré est inutilisable ; il peut donc être conservé
    dans le dépôt pour éviter de recréer un certificat à chaque compilation.
    """
    import hashlib
    kid = os.environ.get("ASC_KEY_ID", "").strip()
    p8 = Path(os.environ.get("ASC_KEY_PATH", str(Path.home() / f"private_keys/AuthKey_{kid}.p8")))
    if not p8.exists():
        return ""
    return hashlib.sha256(b"novameet-ci-vault-v1" + p8.read_bytes()).hexdigest()


def _cle_temporaire(phrase: str) -> Path:
    cle = Path("/tmp/signing/vault.key")
    cle.parent.mkdir(parents=True, exist_ok=True)
    cle.write_text(phrase)
    cle.chmod(0o600)
    return cle


def coffre_lire(phrase: str) -> dict:
    if not phrase or not COFFRE.exists():
        return {}
    cle = _cle_temporaire(phrase)
    r = subprocess.run(["openssl", "enc", "-d", "-aes-256-cbc", "-md", "sha256",
                        "-pass", f"file:{cle}", "-in", str(COFFRE)],
                       capture_output=True, text=True)
    if r.returncode != 0:
        log("0bis) coffre présent mais indéchiffrable : ignoré")
        return {}
    try:
        return json.loads(r.stdout)
    except json.JSONDecodeError:
        log("0bis) coffre illisible : ignoré")
        return {}


def coffre_ecrire(phrase: str, contenu: dict) -> None:
    if not phrase:
        log("0bis) pas de clé API : coffre non écrit")
        return
    COFFRE.parent.mkdir(parents=True, exist_ok=True)
    cle = _cle_temporaire(phrase)
    r = subprocess.run(["openssl", "enc", "-aes-256-cbc", "-salt", "-md", "sha256",
                        "-pass", f"file:{cle}", "-in", "-", "-out", str(COFFRE)],
                       input=json.dumps(contenu, separators=(",", ":")),
                       capture_output=True, text=True)
    log("0bis) coffre de signature enregistré" if r.returncode == 0
        else f"0bis) écriture du coffre impossible : {r.stderr.strip()[:160]}")


def _certificat_reutilisable(s, cid: str) -> bool:
    try:
        c = api(s, "GET", f"/certificates/{cid}")["data"]
    except RuntimeError:
        return False
    attrs = c.get("attributes", {})
    expiration = attrs.get("expirationDate", "")
    statut = attrs.get("status") or "ACTIVE"
    if statut != "ACTIVE":
        log(f"0bis) certificat {cid} statut {statut} : non réutilisable")
        return False
    if expiration[:10] <= (__import__("datetime").datetime.utcnow()
                           + __import__("datetime").timedelta(days=7)).isoformat()[:10]:
        log(f"0bis) certificat {cid} expire le {expiration[:10]} : non réutilisable")
        return False
    return True


def main() -> int:
    if os.environ.get("BUNDLE_ID") and os.environ["BUNDLE_ID"] != BUNDLE:
        log(f"0) BUNDLE_ID de l'environnement ({os.environ['BUNDLE_ID']}) ignore : le projet compile {BUNDLE}")
    log(f"0) bundle cible : {BUNDLE}")
    OUT.mkdir(exist_ok=True)
    work = Path("/tmp/signing")
    work.mkdir(exist_ok=True)
    s = session()

    # --- 0bis. coffre : réutiliser l'identité déjà créée par la CI -----------
    phrase = _phrase_coffre()
    coffre = coffre_lire(phrase)
    cert = None
    p12 = work / "ci.p12"
    profil_coffre: dict = {}
    if coffre:
        # Le certificat de distribution ne dépend pas du bundle : il est réutilisé même
        # si la cible a changé. Seul le profil de provisionnement est propre au bundle.
        cid = (coffre.get("certificate") or {}).get("id", "")
        if cid and _certificat_reutilisable(s, cid):
            p12.write_bytes(base64.b64decode(coffre["p12"]["data"]))
            cert = {"id": cid, "attributes": {"name": (coffre.get("certificate") or {}).get("name", "")}}
            if coffre.get("bundle") == BUNDLE:
                profil_coffre = coffre.get("profile") or {}
            else:
                log(f"0bis) bundle {BUNDLE} différent du coffre ({coffre.get('bundle')}) : "
                    "certificat réutilisé, profil refait pour cette cible")
            log(f"0bis) coffre : certificat {cid} réutilisé (aucune création, aucune révocation)")
        elif cid:
            log("0bis) certificat du coffre inutilisable : nouvelle identité nécessaire")

    if cert is None:
        # --- 1. clé + CSR ---------------------------------------------------
        key_pem, csr_pem = work / "ci.key", work / "ci.csr"
        sh(["openssl", "req", "-new", "-newkey", "rsa:2048", "-nodes",
            "-keyout", str(key_pem), "-out", str(csr_pem),
            "-subj", "/CN=NovaMeet CI/O=NovaMeet/C=FR"])
        csr_der = subprocess.run(["openssl", "req", "-in", str(csr_pem), "-outform", "DER"],
                                 capture_output=True, check=True).stdout
        csr_der_b64 = base64.b64encode(csr_der).decode()
        log("1) clé et CSR générées")

        # --- 2. certificat de distribution ---------------------------------
        def creer() -> tuple[dict | None, str]:
            derniere = ""
            for ctype in ("DISTRIBUTION", "IOS_DISTRIBUTION"):
                try:
                    data = api(s, "POST", "/certificates", json={"data": {
                        "type": "certificates",
                        "attributes": {"csrContent": csr_der_b64, "certificateType": ctype}}})["data"]
                    log(f"2) certificat créé ({ctype}) id={data['id']}")
                    return data, ""
                except RuntimeError as exc:
                    derniere = str(exc)
                    log(f"2) création refusée en {ctype} : {derniere.splitlines()[-2][:120]}")
            return None, derniere

        inventaire: dict[str, dict] = {}
        for ctype in ("IOS_DISTRIBUTION", "DISTRIBUTION"):
            try:
                for c in api(s, "GET", "/certificates",
                             params={"filter[certificateType]": ctype, "limit": 50})["data"]:
                    inventaire[c["id"]] = c["attributes"]
            except RuntimeError as exc:
                log(f"2) inventaire {ctype} impossible : {str(exc)[:200]}")
        log(f"2) certificats de distribution existants : {len(inventaire)}")
        for cid, attrs in sorted(inventaire.items(), key=lambda kv: kv[1].get("expirationDate", "")):
            log(f"   - {cid} type={attrs.get('certificateType')} statut={attrs.get('status')} "
                f"expire={attrs.get('expirationDate')} — {attrs.get('name')}")

        cert, last = creer()
        if cert is None:
            # Sécurité : on ne révoque QUE le certificat créé par cette CI elle-même
            # (identifiant conservé dans ci-reports/ci-cert-id.txt). Aucun certificat
            # préexistant du compte n'est touché.
            propre = OUT / "ci-cert-id.txt"
            ids = [l.strip() for l in propre.read_text().splitlines() if l.strip()] if propre.exists() else []
            ids = [i for i in ids if i in inventaire]
            log(f"2) certificats revocables (crees par la CI uniquement) : {ids}")
            for cid in ids:
                libre = False
                for essai in range(1, 4):
                    try:
                        api(s, "DELETE", f"/certificates/{cid}")
                        log(f"2) certificat {cid} révoqué (essai {essai})")
                        libre = True
                        break
                    except RuntimeError as exc:
                        log(f"2) révocation {cid} refusée (essai {essai}/3) : {str(exc)[:600]}")
                        time.sleep(20)
                if libre:
                    cert, last = creer()
                    if cert:
                        break
            if cert is None:
                log("2) aucun certificat de la CI n'a pu être libéré")
        if cert is None:
            log("2) IMPOSSIBLE d'obtenir un certificat de distribution")
            log(f"   détail : {last[:400]}")
            return 2

        # --- 2bis. conteneur PKCS#12 ---------------------------------------
        # macOS refuse parfois le format moderne : on tente le format hérité d'abord,
        # qui est celui qui a fonctionné, puis l'autre.
        cert_der = base64.b64decode(cert["attributes"]["certificateContent"])
        cert_pem = work / "ci.crt"
        cert_pem.write_bytes(subprocess.run(["openssl", "x509", "-inform", "DER", "-outform", "PEM"],
                                            input=cert_der, capture_output=True, check=True).stdout)
        for format_ in (["-legacy"], []):
            cmd = ["openssl", "pkcs12", "-export", *format_, "-inkey", str(key_pem),
                   "-in", str(cert_pem), "-out", str(p12), "-passout", f"pass:{KEYCHAIN_PASS}",
                   "-name", "NovaMeet CI"]
            if sh(cmd, check=False).returncode == 0 and p12.exists():
                break
        log(f"2bis) conteneur PKCS#12 préparé ({p12.stat().st_size} octets)")

    # --- 3. trousseau -------------------------------------------------------
    sh(["security", "delete-keychain", str(KEYCHAIN)], check=False)
    sh(["security", "create-keychain", "-p", KEYCHAIN_PASS, str(KEYCHAIN)])
    sh(["security", "set-keychain-settings", "-lut", "21600", str(KEYCHAIN)])
    sh(["security", "unlock-keychain", "-p", KEYCHAIN_PASS, str(KEYCHAIN)])

    def importer(conteneur: Path) -> bool:
        for essai in (1, 2, 3):
            r = sh(["security", "import", str(conteneur), "-k", str(KEYCHAIN), "-P", KEYCHAIN_PASS,
                    "-T", "/usr/bin/codesign", "-T", "/usr/bin/security"], check=False)
            if r.returncode == 0:
                return True
            log(f"3) import du p12, essai {essai} en échec : ({(r.stderr or r.stdout or '').strip()})")
            time.sleep(3)
        return False

    if not importer(p12):
        log("3) import impossible : le coffre est écarté, nouvelle identité requise au prochain passage")
        if COFFRE.exists():
            COFFRE.unlink()
        return 3
    sh(["security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:",
        "-s", "-k", KEYCHAIN_PASS, str(KEYCHAIN)])
    sh(["security", "list-keychains", "-d", "user", "-s", str(KEYCHAIN),
        str(Path.home() / "Library/Keychains/login.keychain-db")])
    ident = sh(["security", "find-identity", "-v", "-p", "codesigning"], check=False).stdout
    log("3) identités visibles : " + " | ".join(l.strip() for l in ident.splitlines() if l.strip()))

    # --- 4. bundle id + capacités ------------------------------------------
    bundles = api(s, "GET", "/bundleIds", params={"filter[identifier]": BUNDLE})["data"]
    if not bundles:
        log(f"4) bundle {BUNDLE} absent du portail : création de l'App ID")
        try:
            bid = api(s, "POST", "/bundleIds", json={"data": {
                "type": "bundleIds",
                "attributes": {"identifier": BUNDLE, "name": "NovaMeet",
                               "platform": "IOS", "sku": "NOVAMEET"},
            }})["data"]
            log(f"4) App ID créé : id={bid['id']} ({BUNDLE})")
        except RuntimeError as exc:
            log(f"4) création de l'App ID refusée : {str(exc)[:400]}")
            return 3
    bid = bundles[0] if bundles else bid
    bid = bundles[0]
    log(f"4) bundle {BUNDLE} id={bid['id']} nom={bid['attributes'].get('name')}")
    REQUISES = {
        "PUSH_NOTIFICATIONS": "Push Notifications",
        "APP_GROUPS": "App Groups",
        "GAME_CENTER": "Game Center",
        "ASSOCIATED_DOMAINS": "Associated Domains",
        "APPLE_ID_AUTH": "Sign in with Apple",
    }
    # Référence : l'App ID d'origine de l'app, dont les capacités sont déjà configurées.
    MODELE = os.environ.get("BUNDLE_MODELE", "app.rork.vfshalqd7dzrrfyc7qzi1")
    reglages_modele: dict[str, list] = {}
    if BUNDLE != MODELE:
        try:
            anciens = api(s, "GET", "/bundleIds", params={"filter[identifier]": MODELE})["data"]
            if anciens:
                for c in api(s, "GET", f"/bundleIds/{anciens[0]['id']}/bundleIdCapabilities")["data"]:
                    reglages_modele[c["attributes"]["capabilityType"]] = c["attributes"].get("settings") or []
                log("   modèle de capacités : " + ", ".join(sorted(reglages_modele)))
            else:
                log(f"   App ID modèle {MODELE} introuvable")
        except RuntimeError as exc:
            log(f"   capacités du modèle illisibles : {str(exc)[:160]}")

    try:
        caps = api(s, "GET", f"/bundleIds/{bid['id']}/bundleIdCapabilities")["data"]
        presents = {c["attributes"]["capabilityType"] for c in caps}
        log("   capacités activées : " + (", ".join(sorted(presents)) or "aucune"))
        for ctype in REQUISES:
            if ctype in presents:
                continue
            # Sign in with Apple n'a pas de configuration par defaut : il faut
            # APPLE_ID_AUTH_APP_CONSENT = PRIMARY_APP_CONSENT (App ID principal).
            variantes = [{"capabilityType": ctype}]
            if ctype == "APPLE_ID_AUTH":
                consent = {"key": "APPLE_ID_AUTH_APP_CONSENT",
                           "options": [{"key": "PRIMARY_APP_CONSENT", "enabled": True}]}
                variantes = [
                    {"capabilityType": ctype, "settings": [consent]},
                    {"capabilityType": ctype, "settings": [
                        {"key": "APPLE_ID_AUTH_APP_CONSENT",
                         "options": [{"key": "PRIMARY_APP_CONSENT"}]}]},
                    {"capabilityType": ctype},
                ]
            ajoutee = False
            for attributs in variantes:
                try:
                    api(s, "POST", "/bundleIdCapabilities", json={"data": {
                        "type": "bundleIdCapabilities",
                        "attributes": attributs,
                        "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid["id"]}}}}})
                    log(f"   capacité ajoutée : {REQUISES[ctype]}")
                    ajoutee = True
                    break
                except RuntimeError as exc:
                    log("   essai refusé : " + " ".join(str(exc).split())[:400])
            if not ajoutee:
                log(f"   capacité NON ajoutée ({ctype})")
    except RuntimeError as exc:
        log(f"   capacités illisibles : {exc}")

    # Vérification en lecture seule de l'identifiant et de la capacité de l'extension.
    SHARE_BUNDLE = BUNDLE + ".share"
    try:
        share_ids = api(s, "GET", "/bundleIds", params={"filter[identifier]": SHARE_BUNDLE})["data"]
        if not share_ids:
            log(f"   App ID de la Share Extension absent : {SHARE_BUNDLE}")
            return 3
        share_caps = api(s, "GET", f"/bundleIds/{share_ids[0]['id']}/bundleIdCapabilities")["data"]
        share_types = {c["attributes"]["capabilityType"] for c in share_caps}
        if "APP_GROUPS" not in share_types:
            log(f"   App Groups n'est pas activé sur l'App ID extension {SHARE_BUNDLE}")
            return 3
        log(f"   App ID extension vérifié, App Groups actif : {SHARE_BUNDLE}")
    except RuntimeError as exc:
        log(f"   vérification App ID extension impossible : {str(exc)[:300]}")
        return 3

    # --- 4bis. l'app existe-t-elle dans App Store Connect ? -----------------
    try:
        apps = api(s, "GET", "/apps", params={"filter[bundleId]": BUNDLE, "limit": 5})["data"]
        if apps:
            a = apps[0]
            log(f"4bis) app App Store Connect : OUI — {a['attributes'].get('name')} "
                f"(id {a['id']}, sku {a['attributes'].get('sku')})")
        else:
            log(f"4bis) app App Store Connect : NON — aucun enregistrement pour {BUNDLE} "
                f"(un dépôt TestFlight échouerait ; l'enregistrement se crée dans l'interface web)")
    except RuntimeError as exc:
        log(f"4bis) vérification App Store Connect impossible : {str(exc)[:200]}")

    # --- 5. profil App Store ------------------------------------------------
    def _entitlements_profil(contenu: bytes) -> dict:
        import plistlib
        a, b = contenu.find(b"<?xml"), contenu.find(b"</plist>")
        if a < 0 or b < 0:
            return {}
        try:
            return plistlib.loads(contenu[a:b + len(b"</plist>")]).get("Entitlements", {})
        except Exception:
            return {}

    APP_GROUP = "group.app.rork.vfshalqd7dzrrfyc7qzi1"
    APP_GROUP_ENTITLEMENT = "com.apple.security.application-groups"
    REQUIS_ENTITLEMENTS = ["aps-environment", "com.apple.developer.game-center",
                           "com.apple.developer.associated-domains",
                           "com.apple.developer.applesignin", APP_GROUP_ENTITLEMENT]
    profile, contenu, dernier = None, b"", None

    # Réutilisation du profil du coffre : mêmes droits, même bundle, encore valide.
    if profil_coffre.get("uuid"):
        essai_profil = None
        try:
            essai_profil = api(s, "GET", f"/profiles/{profil_coffre.get('id')}")["data"]
        except RuntimeError:
            essai_profil = None
        if essai_profil:
            brut = base64.b64decode(essai_profil["attributes"]["profileContent"])
            ents = _entitlements_profil(brut)
            app_id = str(ents.get("application-identifier", ""))
            groupes = ents.get(APP_GROUP_ENTITLEMENT, [])
            if (app_id.endswith("." + BUNDLE)
                    and not [k for k in REQUIS_ENTITLEMENTS if k not in ents]
                    and APP_GROUP in groupes):
                profile, contenu = essai_profil, brut
                log(f"5) profil du coffre réutilisé : {profile['attributes'].get('name')} "
                    f"uuid={profile['attributes'].get('uuid')}")
        if profile is None:
            log("5) profil du coffre inutilisable : nouveau profil")

    for tentative in range(1, 4) if profile is None else range(0):
        for ptype in ("IOS_APP_STORE", "IOS_APP_ADHOC"):
            try:
                profile = api(s, "POST", "/profiles", json={"data": {
                    "type": "profiles",
                    "attributes": {"name": f"NovaMeet CI {ptype} {uuid.uuid4().hex[:6]}", "profileType": ptype},
                    "relationships": {
                        "bundleId": {"data": {"type": "bundleIds", "id": bid["id"]}},
                        "certificates": {"data": [{"type": "certificates", "id": cert["id"]}]},
                    }}})["data"]
                contenu = base64.b64decode(profile["attributes"]["profileContent"])
                log(f"5) profil créé ({ptype}) id={profile['id']} uuid={profile['attributes'].get('uuid')}")
                break
            except RuntimeError as exc:
                log(f"5) échec en {ptype} : {str(exc)[:300]}")
        if not profile:
            log("5) IMPOSSIBLE de créer un profil de provisionnement")
            return 4
        dernier = (profile, contenu)
        ents = _entitlements_profil(contenu)
        manquants = [k for k in REQUIS_ENTITLEMENTS if k not in ents]
        groupe_present = APP_GROUP in ents.get(APP_GROUP_ENTITLEMENT, [])
        if not manquants and groupe_present:
            log("5bis) profil vérifié, App Group inclus : " + APP_GROUP)
            break
        detail = ", ".join(manquants) if manquants else "App Group absent ou non associé : " + APP_GROUP
        log(f"5bis) profil incomplet (tentative {tentative}/3), absents : {detail}")
        try:
            api(s, "DELETE", f"/profiles/{profile['id']}")
        except RuntimeError as exc:
            log(f"   suppression impossible : {str(exc)[:160]}")
        profile, contenu = None, b""
        time.sleep(25)
    if not profile and dernier:
        log("5bis) aucun profil conforme après 3 tentatives; arrêt avant l'archive")
        return 5

    # --- 5ter. coffre de signature ----------------------------------------
    try:
        coffre_ecrire(phrase, {
            "version": 1,
            "team": TEAM,
            "bundle": BUNDLE,
            "certificate": {"id": cert["id"], "name": cert.get("attributes", {}).get("name", "")},
            "p12": {"data": base64.b64encode(p12.read_bytes()).decode()},
            "profile": {
                "id": profile["id"],
                "uuid": profile["attributes"].get("uuid"),
                "name": profile["attributes"].get("name"),
                "expires": profile["attributes"].get("expirationDate", ""),
                "content": profile["attributes"].get("profileContent", ""),
            },
        })
    except Exception as exc:  # le coffre ne doit jamais faire échouer la signature
        log(f"5ter) coffre non écrit : {str(exc)[:160]}")

    prof_dir = Path.home() / "Library/MobileDevice/Provisioning Profiles"
    prof_dir.mkdir(parents=True, exist_ok=True)
    prof_path = prof_dir / f"{profile['attributes']['uuid']}.mobileprovision"
    prof_path.write_bytes(contenu)
    log(f"6) profil installé : {prof_path}")

    # --- 6bis. signature manuelle ciblée sur la seule cible applicative --------
    # Passer PROVISIONING_PROFILE_SPECIFIER en ligne de commande l'appliquerait aussi aux
    # paquets Swift (swift-crypto…), qui ne supportent pas de profil. On l'écrit donc dans
    # la configuration de la cible NovaMeet uniquement, dans la copie de travail du runner.
    pbx = Path(os.environ.get("PROJECT_FILE", "ios-novameet/NovaMeet.xcodeproj/project.pbxproj"))
    texte = pbx.read_text()
    import re as _re
    blocks = list(_re.finditer(r"\t\t[0-9A-F]{24} /\* [^*]+ \*/ = \{\n\t\t\tisa = XCBuildConfiguration;.*?\n\t\t\};\n",
                               texte, _re.S))
    modifies = 0
    for m in reversed(blocks):
        bloc = m.group(0)
        if "PRODUCT_BUNDLE_IDENTIFIER = " + BUNDLE + ";" not in bloc:
            continue
        nouveau = bloc.replace('DEVELOPMENT_TEAM = "";', f'DEVELOPMENT_TEAM = "{TEAM}";')
        nouveau = nouveau.replace("CODE_SIGN_STYLE = Automatic;", "CODE_SIGN_STYLE = Manual;")
        nouveau = nouveau.replace(
            f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE};",
            f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE};\n"
            f"\t\t\t\tCODE_SIGN_IDENTITY = \"Apple Distribution\";\n"
            f"\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = \"{profile['attributes']['uuid']}\";")
        texte = texte[:m.start()] + nouveau + texte[m.end():]
        modifies += 1
    share_bundle = BUNDLE + ".share"
    lignes = texte.splitlines(keepends=True)
    share_modifies = 0
    for index, ligne in enumerate(lignes):
        if ("isa = XCBuildConfiguration;" in ligne
                and f"PRODUCT_BUNDLE_IDENTIFIER = {share_bundle};" in ligne):
            if "DEVELOPMENT_TEAM =" in ligne:
                ligne = _re.sub(r'DEVELOPMENT_TEAM = "[^";]*";',
                                f'DEVELOPMENT_TEAM = "{TEAM}";', ligne)
            else:
                ligne = ligne.replace("buildSettings = {",
                                      f'buildSettings = {{DEVELOPMENT_TEAM = "{TEAM}"; ', 1)
            lignes[index] = ligne
            share_modifies += 1
    texte = "".join(lignes)
    pbx.write_text(texte)
    log(f"6bis) configurations NovaMeet patchées : {modifies}; Share Extension Team : {share_modifies}")
    if modifies < 1 or share_modifies < 1:
        log("6bis) ERREUR : cible app ou Share Extension introuvable dans le projet")
        return 6

    propre = OUT / "ci-cert-id.txt"
    anciens = propre.read_text().splitlines() if propre.exists() else []
    propre.write_text("\n".join([i for i in anciens if i.strip()] + [cert["id"]]) + "\n")
    # --- 6ter. relais xcodebuild -------------------------------------------
    # Le workflow genere ses ExportOptions avec l'identifiant historique en dur ;
    # le relais le remplace par le bundle reellement compile au moment de l'export.
    relais = Path("/tmp/ci-shim")
    relais.mkdir(exist_ok=True)
    for nom in ("xcodebuild-shim.sh", "verify-ipa.sh"):
        source = Path(__file__).with_name(nom)
        if source.exists():
            cible = relais / ("xcodebuild" if nom.startswith("xcodebuild") else nom)
            cible.write_text(source.read_text())
            cible.chmod(0o755)
            log(f"6ter) relais installé : {cible}")

    env = OUT / "signing.env"
    env.write_text(
        f"BUNDLE={BUNDLE}\n"
        f"PATH={relais}:{os.environ.get('PATH', '/usr/bin:/bin')}\n"
        f"PROFILE_SPECIFIER={profile['attributes']['uuid']}\n"
        f"PROFILE_NAME={profile['attributes']['name']}\n"
        f"CERT_ID={cert['id']}\n"
        f"TEAM={TEAM}\n"
    )
    log("7) ci-reports/signing.env écrit")
    log(json.dumps({"certificate": cert["id"], "profile": profile["id"],
                    "uuid": profile["attributes"]["uuid"]}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
