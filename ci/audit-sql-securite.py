#!/usr/bin/env python3
"""Analyse statique de sécurité du schéma NovaMeet à partir des migrations du dépôt.

Reconstitue l'état final (dernière définition gagnante) et signale :
  1. fonctions SECURITY DEFINER sans `set search_path` (risque réel d'injection de search_path) ;
  2. tables avec RLS activée mais aucune politique (aucun accès possible : à vérifier, pas une fuite) ;
  3. tables publiques sans RLS (exposition dépendante des GRANT).
Aucune connexion, aucune écriture.
"""
from __future__ import annotations
import re
from pathlib import Path

DOSSIER = Path(__file__).resolve().parent.parent / "backend" / "migrations-audit"
fichiers = sorted(f for f in DOSSIER.glob("*.sql") if "rollback" not in f.name)

fonctions: dict[str, dict] = {}
tables: dict[str, dict] = {}

re_fonction = re.compile(
    r"create\s+or\s+replace\s+function\s+(?:public\.)?([a-z_0-9]+)\s*\(([^)]*)\)(.*?)\bas\s+\$\$",
    re.I | re.S)
re_table = re.compile(r"create\s+table\s+(?:if\s+not\s+exists\s+)?(?:public\.)?([a-z_0-9]+)", re.I)
re_rls = re.compile(r"alter\s+table\s+(?:public\.)?([a-z_0-9]+)\s+enable\s+row\s+level\s+security", re.I)
re_policy = re.compile(r"create\s+policy\s+\"[^\"]+\"\s+on\s+(?:public\.)?([a-z_0-9]+)", re.I)
re_droppolicy = re.compile(r"drop\s+policy\s+(?:if\s+exists\s+)?\"[^\"]+\"\s+on\s+(?:public\.)?([a-z_0-9]+)", re.I)

for f in fichiers:
    s = f.read_text()
    for m in re_fonction.finditer(s):
        nom, entete = m.group(1).lower(), m.group(3).lower()
        definer = "security definer" in entete
        chemin = bool(re.search(r"set\s+search_path", entete))
        if nom not in fonctions or definer:
            fonctions[nom] = {"definer": definer, "search_path": chemin, "fichier": f.name}
    for m in re_table.finditer(s):
        t = tables.setdefault(m.group(1).lower(), {"rls": False, "policies": 0})
        t.setdefault("fichier", f.name)
    for m in re_rls.finditer(s):
        tables.setdefault(m.group(1).lower(), {"rls": False, "policies": 0})["rls"] = True
    for m in re_policy.finditer(s):
        t = tables.setdefault(m.group(1).lower(), {"rls": False, "policies": 0})
        t["policies"] = t.get("policies", 0) + 1

exec_def = {k: v for k, v in fonctions.items() if v["definer"]}
sans_chemin = {k: v for k, v in exec_def.items() if not v["search_path"]}
rls_sans_politique = {t: v for t, v in tables.items() if v["rls"] and v["policies"] == 0}
sans_rls = {t: v for t, v in tables.items() if not v["rls"]}

print(f"Migrations analysées : {len(fichiers)}")
print(f"Fonctions SECURITY DEFINER : {len(exec_def)}")
print(f"\n1) SECURITY DEFINER sans `set search_path` : {len(sans_chemin)}")
for k in sorted(sans_chemin):
    print(f"   - {k}  ({sans_chemin[k]['fichier']})")
print(f"\n2) Tables RLS activée sans aucune politique : {len(rls_sans_politique)}")
for k in sorted(rls_sans_politique):
    print(f"   - {k}")
print(f"\n3) Tables sans RLS dans les migrations : {len(sans_rls)}")
for k in sorted(sans_rls):
    print(f"   - {k}")
