#!/usr/bin/env python3
"""Applique un fichier SQL du dossier `backend/migrations-audit/` à la base de production.

Deux voies, aucune clé n'est inventée :

  1. SUPABASE_DB_URL     chaîne PostgreSQL du tableau de bord
                         (Project Settings → Database → Connection string → URI)
                         → exécution avec `psql -v ON_ERROR_STOP=1`, en une transaction.
  2. SUPABASE_ACCESS_TOKEN + SUPABASE_PROJECT_REF
                         jeton personnel Supabase → API de gestion
                         (POST /v1/projects/<ref>/database/query)

Sans l'une de ces variables, le script ne modifie rien : il affiche seulement la liste
des fichiers, l'objet de chacun et l'état de la production (`ci/schema-audit.py`).

Usage :
  python3 ci/deploy-migrations.py                 # simulation : que ferait-il ?
  python3 ci/deploy-migrations.py 45 48          # applique 45 puis 48, dans cet ordre
  python3 ci/deploy-migrations.py 48 --verifier    # relit la production après coup
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent
DOSSIER = RACINE / "backend" / "migrations-audit"
CONFIG = json.loads((RACINE / "ci" / "config.json").read_text())

INTERDITS = ("drop table public.profiles", "drop table public.posts",
             "drop table public.stories", "drop table public.notifications",
             "truncate", "delete from public.profiles")


def fichiers(numeros: list[str]) -> list[Path]:
    tous = sorted(p for p in DOSSIER.glob("*.sql") if "rollback" not in p.name)
    if not numeros:
        return tous
    choisis: list[Path] = []
    for numero in numeros:
        trouves = [p for p in tous if p.name.startswith(f"{numero}_")]
        if not trouves:
            raise SystemExit(f"aucun fichier de migration ne commence par {numero}_")
        choisis += [p for p in trouves if p not in choisis]
    return choisis


def garde_fou(sql: str, chemin: Path) -> None:
    texte = sql.lower()
    for interdit in INTERDITS:
        if interdit in texte:
            raise SystemExit(f"{chemin.name} contient « {interdit} » : refusé par sécurité")


def via_psql(sql: str, dsn: str) -> None:
    r = subprocess.run(["psql", dsn, "-v", "ON_ERROR_STOP=1", "--single-transaction", "-q", "-f", "-"],
                       input=sql, text=True, capture_output=True)
    if r.returncode != 0:
        raise SystemExit(f"psql a échoué :\n{r.stderr[-3000:]}")
    print("appliqué via psql (transaction unique, arrêt à la première erreur)")


def via_api(sql: str, jeton: str, ref: str) -> None:
    requete = urllib.request.Request(
        f"https://api.supabase.com/v1/projects/{ref}/database/query",
        data=json.dumps({"query": sql}).encode(),
        method="POST",
    )
    requete.add_header("Authorization", f"Bearer {jeton}")
    requete.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(requete, timeout=180) as r:
            print(f"appliqué via l'API de gestion Supabase (HTTP {r.status})")
    except urllib.error.HTTPError as e:
        raise SystemExit(f"API de gestion : HTTP {e.code} — {e.read(1200).decode('utf-8', 'replace')}")


def audit_rapide() -> None:
    script = RACINE / "ci" / "schema-audit.py"
    if script.exists():
        subprocess.run([sys.executable, str(script), "--quick"], cwd=RACINE, check=False)


def main() -> int:
    numeros = [a for a in sys.argv[1:] if not a.startswith("-")]
    cibles = fichiers(numeros)
    dsn = os.environ.get("SUPABASE_DB_URL", "").strip()
    jeton = os.environ.get("SUPABASE_ACCESS_TOKEN", "").strip()
    ref = os.environ.get("SUPABASE_PROJECT_REF", CONFIG["project_ref"]).strip()

    print(f"projet visé : {ref} — {len(cibles)} fichier(s)")
    for f in cibles:
        print(f"  - {f.name}")

    if not dsn and not jeton:
        print("\nAUCUNE VOIE D'ÉCRITURE DISPONIBLE.")
        print("  Définir SUPABASE_DB_URL (chaîne PostgreSQL) ou SUPABASE_ACCESS_TOKEN,")
        print("  ou coller 48_catch_up_prod.sql dans le SQL Editor du tableau de bord.")
        print("\nétat actuel de la production :")
        audit_rapide()
        return 2

    for f in cibles:
        sql = f.read_text(encoding="utf-8")
        garde_fou(sql, f)
        print(f"\n→ {f.name} ({len(sql)} octets)")
        if dsn:
            via_psql(sql, dsn)
        else:
            via_api(sql, jeton, ref)

    print("\nvérification :")
    audit_rapide()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
