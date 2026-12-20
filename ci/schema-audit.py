#!/usr/bin/env python3
"""Carte de ce qui est REELLEMENT deploye sur le backend de production.

Le projet Supabase de production (konpsvqdyqrbmcfefabu) n'est pas administrable
depuis cet environnement : il n'existe ni cle service_role, ni SUPABASE_DB_URL.
On interroge donc PostgREST avec la cle PUBLIQUE, qui distingue trois cas :

  * table absente          -> HTTP 404  PGRST205
  * colonne absente        -> HTTP 400  42703  (PostgREST valide la colonne
                              avant de verifier les privileges)
  * objet present          -> HTTP 401  42501  (permission refusee pour anon)

C'est suffisant pour dresser la liste exacte des objets manquants, et donc pour
ne jamais faire dependre l'application d'un objet qui n'existe pas encore.

Usage :
  python3 ci/schema-audit.py                 # rapport lisible
  python3 ci/schema-audit.py --json          # rapport machine
  python3 ci/schema-audit.py --write rapport.json
"""
from __future__ import annotations

import json
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent
MIGRATIONS = RACINE / "backend" / "migrations-audit"
CONFIG = json.loads((RACINE / "ci" / "config.json").read_text())
URL = CONFIG["url"].rstrip("/")
CLE = CONFIG["anon_key"]

# Colonnes que la production possede deja et que le code utilise : on les teste
# meme si aucune migration du depot ne les declare (schema historique).
EXTRA_TABLE_COLUMNS: dict[str, list[str]] = {
    "profiles": ["id", "username", "display_name", "first_name", "last_name", "avatar_url",
                 "bio", "created_at", "updated_at", "last_seen_at", "show_last_seen",
                 "show_online_status", "privacy_last_seen", "settings", "preferences",
                 "email", "is_official", "is_verified"],
    "follows": ["follower_id", "following_id", "followed_id", "created_at", "status",
                "accepted_at", "id"],
    "user_presence": ["user_id", "last_seen", "is_online", "updated_at"],
    "founder_invitations": ["id", "created_by", "token_hash", "note", "expires_at",
                            "used_by", "used_at", "revoked_at", "invited_user_id",
                            "email", "code", "created_at"],
    "story_replies": ["id", "story_id", "user_id", "body", "created_at"],
    "messages": ["id", "conversation_id", "sender_id", "user_id", "body", "kind",
                 "created_at", "media_url", "story_id"],
    "notifications": ["id", "user_id", "actor_id", "kind", "post_id", "story_id",
                      "comment_id", "channel_id", "body", "read_at", "created_at"],
    "stories": ["id", "user_id", "media_url", "thumb_url", "created_at", "expires_at"],
    "posts": ["id", "user_id", "kind", "caption", "media_url", "thumb_url",
              "created_at", "publish_at"],
}


def appel(chemin: str, methode: str = "GET") -> tuple[int, dict]:
    entetes = {"apikey": CLE, "Authorization": f"Bearer {CLE}", "Content-Type": "application/json"}
    requete = urllib.request.Request(URL + chemin, headers=entetes, method=methode,
                                     data=b"{}" if methode == "POST" else None)
    try:
        with urllib.request.urlopen(requete, timeout=20) as r:
            return r.status, {"raw": r.read(200).decode("utf-8", "replace")}
    except urllib.error.HTTPError as e:
        corps = e.read(400).decode("utf-8", "replace")
        try:
            return e.code, json.loads(corps)
        except json.JSONDecodeError:
            return e.code, {"raw": corps}
    except Exception as e:  # reseau
        return 0, {"erreur": repr(e)}


def tables_et_colonnes_du_depot() -> dict[str, set[str]]:
    """Extrait des migrations les tables creees et les colonnes qu'elles declarent."""
    tables: dict[str, set[str]] = {}
    for f in sorted(MIGRATIONS.glob("*.sql")):
        sql = f.read_text(encoding="utf-8", errors="replace")
        # create table [if not exists] [public.]nom ( ... );
        for m in re.finditer(r"create\s+table\s+(?:if\s+not\s+exists\s+)?(?:public\.)?([a-z_0-9]+)\s*\((.*?)\n\s*\)\s*;",
                             sql, re.S | re.I):
            nom, corps = m.group(1), m.group(2)
            cols = tables.setdefault(nom, set())
            for ligne in corps.splitlines():
                ligne = ligne.strip().rstrip(",")
                if not ligne or ligne.startswith("--"):
                    continue
                if re.match(r"(constraint|primary\s+key|unique|foreign\s+key|check|exclude)\b", ligne, re.I):
                    continue
                c = re.match(r"([a-z_][a-z_0-9]*)\s", ligne + " ", re.I)
                if c:
                    cols.add(c.group(1).lower())
        # alter table ... add column [if not exists] nom
        for m in re.finditer(r"alter\s+table\s+(?:if\s+exists\s+)?(?:public\.)?([a-z_0-9]+)\s+(.*?);",
                             sql, re.S | re.I):
            nom, corps = m.group(1), m.group(2)
            for c in re.finditer(r"add\s+column\s+(?:if\s+not\s+exists\s+)?([a-z_][a-z_0-9]*)", corps, re.I):
                tables.setdefault(nom, set()).add(c.group(1).lower())
    for nom, cols in EXTRA_TABLE_COLUMNS.items():
        tables.setdefault(nom, set()).update(cols)
    return tables


def fonctions_du_depot() -> set[str]:
    noms: set[str] = set()
    for f in sorted(MIGRATIONS.glob("*.sql")):
        sql = f.read_text(encoding="utf-8", errors="replace")
        for m in re.finditer(r"create\s+(?:or\s+replace\s+)?function\s+(?:public\.)?([a-z_0-9]+)",
                             sql, re.I):
            noms.add(m.group(1).lower())
    return noms


def audit() -> dict:
    rapport: dict = {"tables": {}, "fonctions": {}}
    for nom, cols in sorted(tables_et_colonnes_du_depot().items()):
        code, corps = appel(f"/rest/v1/{nom}?select=*&limit=1")
        if code == 404 and corps.get("code") == "PGRST205":
            rapport["tables"][nom] = {"presente": False, "colonnes_presentes": [],
                                      "colonnes_absentes": sorted(cols)}
            continue
        presentes, absentes = [], []
        for c in sorted(cols):
            ccode, ccorps = appel(f"/rest/v1/{nom}?select={c}&limit=0")
            if ccode == 400 and str(ccorps.get("code")) == "42703":
                absentes.append(c)
            else:
                presentes.append(c)
        rapport["tables"][nom] = {"presente": True, "colonnes_presentes": presentes,
                                  "colonnes_absentes": absentes}
    for nom in sorted(fonctions_du_depot()):
        code, corps = appel(f"/rest/v1/rpc/{nom}", "POST")
        present = corps.get("code") != "PGRST202"
        rapport["fonctions"][nom] = {"presente": present,
                                     "http": code, "reponse": corps.get("code") or corps.get("raw", "")[:60]}
    return rapport


# Objets dont dépendent les correctifs livrés : vérification rapide à chaque version.
QUICK_CHECKS: list[tuple[str, str | None]] = [
    ("story_replies", None),
    ("founder_invitations", "invited_user_id"),
    ("profiles", "show_last_seen"),
    ("profiles", "show_online_status"),
    ("posts", "thumb_url"),
    ("stories", "thumb_url"),
    ("owner_recovery_codes", None),
]


def audit_rapide() -> int:
    """Contrôle court (7 requêtes) : état des objets dont dépendent les correctifs."""
    manquants = 0
    for table, colonne in QUICK_CHECKS:
        if colonne is None:
            code, corps = appel(f"/rest/v1/{table}?select=*&limit=1")
            present = not (code == 404 and corps.get("code") == "PGRST205")
        else:
            code, corps = appel(f"/rest/v1/{table}?select={colonne}&limit=0")
            present = not (code == 400 and str(corps.get("code")) == "42703")
        if not present:
            manquants += 1
        etat = "present " if present else "ABSENT "
        nom = table if colonne is None else f"{table}.{colonne}"
        print(f"  {etat}{nom}")
    print(f"  derive : {manquants} objet(s) absent(s) en production (informatif)")
    return manquants


def main() -> int:
    if "--quick" in sys.argv:
        audit_rapide()
        return 0
    rapport = audit()
    if "--json" in sys.argv:
        print(json.dumps(rapport, ensure_ascii=False, indent=2))
    else:
        manquantes = [t for t, v in rapport["tables"].items() if not v["presente"]]
        cols = {t: v["colonnes_absentes"] for t, v in rapport["tables"].items()
                if v["presente"] and v["colonnes_absentes"]}
        fman = [f for f, v in rapport["fonctions"].items() if not v["presente"]]
        print(f"Tables du depot      : {len(rapport['tables'])}")
        print(f"  absentes en prod   : {len(manquantes)}  {manquantes}")
        print(f"  colonnes absentes  : {cols}")
        print(f"Fonctions du depot   : {len(rapport['fonctions'])}")
        print(f"  absentes en prod   : {len(fman)}  {fman}")
    if "--write" in sys.argv:
        cible = Path(sys.argv[sys.argv.index("--write") + 1])
        cible.write_text(json.dumps(rapport, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"rapport ecrit : {cible}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
