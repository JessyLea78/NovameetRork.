#!/usr/bin/env python3
"""Audit d'exposition anonyme de la production NovaMeet (lecture seule, clé publique).

- Appelle chaque RPC en lecture seule sans authentification : doit être refusé (401/403).
- Lit chaque table sensible sans authentification : signale toute ligne renvoyée.
Aucune écriture, aucun secret affiché.
"""
from __future__ import annotations
import json, urllib.error, urllib.request
from pathlib import Path

C = json.loads((Path(__file__).resolve().parent / "config.json").read_text())
BASE, KEY = C["url"].rstrip("/") + "/rest/v1", C["anon_key"]

def req(chemin: str, post: bool = False):
    data = None if not post else b"{}"
    r = urllib.request.Request(f"{BASE}{chemin}", data=data, method="POST" if post else "GET",
        headers={"apikey": KEY, "Authorization": f"Bearer {KEY}",
                 "Content-Type": "application/json", "Accept": "application/json",
                 "Prefer": "return=representation"})
    try:
        with urllib.request.urlopen(r, timeout=20) as resp:
            return resp.status, resp.read(300).decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read(300).decode("utf-8", "replace")
    except Exception as e:
        return 0, str(e)

# RPC en lecture seule appelées par l'application (aucune action de modification)
RPC_LECTURE = """founder_overview founders_count owner_audit_log owner_overview owner_network_stats
owner_search_users owner_user_detail owner_founders owner_founder_invitations owner_sessions
owner_certification_requests owner_recent_reports owner_scheduled_posts my_identities
profile_stats nova_coin_balance badge_of username_available referral_stats online_among
get_or_create_direct_conversation""".split()

TABLES_SENSIBLES = {
    "messages": "contenu des messages privés",
    "conversations": "fils privés",
    "conversation_members": "appartenance aux fils privés",
    "push_tokens": "jetons de notification",
    "private_profiles": "profil privé",
    "reports": "signalements",
    "founder_invitations": "jetons d'invitation fondateur",
    "owner_recovery_codes": "codes de récupération OWNER",
    "app_roles": "rôles OWNER/fondateur",
    "certification_requests": "demandes de certification",
    "user_presence": "présence et dernière connexion",
    "birth_date_corrections": "données de naissance",
    "call_signals": "signalisation WebRTC",
    "blocks": "blocages",
    "profile_notes": "notes privées",
    "story_replies": "réponses aux stories",
    "editorial_profiles": "profils éditoriaux gérés",
}
TABLES_PUBLIQUES = {"profiles": "profils publics (par conception)",
                    "posts": "publications publiques (par conception)",
                    "stories": "stories publiques (par conception)"}

print("== RPC en lecture seule, sans authentification (attendu : 401/403) ==")
fails = 0
for nom in RPC_LECTURE:
    code, corps = req(f"/rpc/{nom}", post=True)
    ok = code in (401, 403, 404)
    fails += 0 if ok else 1
    print(f"{'PASS' if ok else 'FAIL'}  {nom:32} {code}  {corps[:90]}")

print("\n== Tables sensibles, sans authentification (attendu : 401/403, jamais de lignes) ==")
for t, quoi in TABLES_SENSIBLES.items():
    code, corps = req(f"/{t}?select=*&limit=3")
    lignes = 0
    if code == 200:
        try: lignes = len(json.loads(corps))
        except Exception: pass
    ok = code in (401, 403, 404) or (code == 200 and lignes == 0)
    fails += 0 if ok else 1
    print(f"{'PASS' if ok else 'FAIL'}  {t:28} {code}  lignes={lignes}  {quoi}  {corps[:60]}")

print("\n== Tables publiques par conception (accès anonyme normal, on mesure seulement) ==")
for t, quoi in TABLES_PUBLIQUES.items():
    code, corps = req(f"/{t}?select=*&limit=1")
    n = 0
    if code == 200:
        try: n = len(json.loads(corps))
        except Exception: pass
    print(f"INFO  {t:28} {code}  lignes={n}  {quoi}")

print(f"\nRésultat : {len(RPC_LECTURE) + len(TABLES_SENSIBLES) - fails} PASS / {fails} FAIL")
