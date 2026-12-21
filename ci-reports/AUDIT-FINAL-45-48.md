# Audit final après application des migrations 45 et 48

Date : 2026-11-28 · Production : `konpsvqdyqrbmcfefabu` (NovaMeet V2) · App : `6832345986`
Mesures faites avec la clé publique uniquement (aucun privilège, aucun secret affiché).
`xhievcvwjbioevrgfnqk` n'a pas été approché.

## 1. `ci/verify-prod.py` — 9 PASS / 0 FAIL

```
PASS  story_replies présente                        401 42501 (RLS + grants fermés)
PASS  founder_invitations.invited_user_id           401 42501
PASS  profiles.show_last_seen                       401 42501
PASS  profiles.show_online_status                   401 42501
PASS  posts.thumb_url                               401 42501
PASS  stories.thumb_url                             401 42501
PASS  owner_recovery_codes                          401 42501
PASS  founder_overview refusée en anonyme           401 42501  ← avant : 200
PASS  assert_owner existe et refuse l'anonyme       401 42501
```

## 2. `ci/audit-anon.py` — 38 PASS / 0 FAIL

- 21 RPC en lecture seule appelées en anonyme : **toutes refusées** (401/403/404).
- 17 tables sensibles (`messages`, `conversations`, `push_tokens`, `private_profiles`,
  `reports`, `founder_invitations`, `owner_recovery_codes`, `app_roles`,
  `certification_requests`, `user_presence`, `birth_date_corrections`, `call_signals`,
  `blocks`, `profile_notes`, `story_replies`, `editorial_profiles`) : **aucune ligne**
  renvoyée en anonyme (401 partout).
- `profiles`, `posts`, `stories` : également fermés en anonyme (401) — l'accès passe
  obligatoirement par une session dans l'application.

## 3. Analyse statique du schéma (52 migrations, dernière définition gagnante)

- Fonctions `SECURITY DEFINER` : **119**, dont **0 sans `set search_path`** → l'alerte
  Supabase « function search path mutable » est sans objet sur ce schéma.
- Tables avec RLS activée mais aucune politique **dans les migrations du dépôt** : 24.
  ⚠️ Non concluant : les politiques de plusieurs de ces tables proviennent du schéma initial
  Rork (hors dépôt). Preuve contraire directe : l'application écrit bien dans `push_tokens`,
  `user_presence`, `call_signals` avec une session utilisateur, et toutes sont fermées en
  anonyme. Un inventaire définitif exige `pg_policies`, inaccessible depuis cette session.
- Tables sans RLS dans les migrations : 14 (`profiles`, `posts`, `messages`, `likes`…).
  Même remarque : RLS activée hors dépôt ; mesuré fermé en anonyme.
