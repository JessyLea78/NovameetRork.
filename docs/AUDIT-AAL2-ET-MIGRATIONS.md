# Audit — exigences `aal2` (2FA) et état réel des migrations

Date : 2026-11-28 · Projet visé : `konpsvqdyqrbmcfefabu` (NovaMeet) · Application : NovaMeet Rork
(`6832345986`, `app.rork.vfshalqd7dzrrfyc7qzi1`).

## 1. Où la 2FA est réellement exigée (audit statique du dépôt)

Recherche exhaustive `grep -rn "aal" backend/migrations-audit/*.sql` :

| Objet | Fichier | Ce qui est exigé | Retiré par |
|---|---|---|---|
| `assert_owner()` | 16_owner_roles | `auth.jwt()->>'aal' = 'aal2'`, sinon `mfa_required` | **migration 45** (réécrit sans clause aal) |
| `claim_owner()` | 16_owner_roles | session `aal2` pour devenir OWNER | **migration 45** |
| Politique `ed profiles owner write` | 16 | `is_owner() AND aal='aal2'` | **migration 45** (recrée avec `is_owner()` seul) |
| Politique `ed posts owner write` | 16 | idem | **migration 45** |
| `acting_uid()` | 17_managed_identities | profil officiel « managed » seulement en `aal2` | **migration 45** |
| `request_certification()` | 34 | `mfa_required` si `aal <> 'aal2'` | **migration 45** |
| `admin_suspend_user()`, `admin_unsuspend_user()`, RPC du centre admin (19, 20, 23), statistiques réseau, invitations fondateur | 19, 20, 23 | aucun `aal` propre : elles appellent `assert_owner()` | de fait, via **migration 45** |

**Conclusion** : toutes les exigences `aal2` du dépôt passent par six objets, et la migration 45
les réécrit tous les six. Aucune autre fonction ne porte la condition. La migration 45 est donc
suffisante — rien d'autre n'est à modifier côté serveur.

Vérification embarquée de la 45 : elle échoue (et annule) si une fonction ou une politique
mentionne encore `aal`, et si `assert_owner()` ne vérifie plus `is_owner()`.

## 2. État réel en production (mesuré, pas supposé)

| Élément | Preuve | État |
|---|---|---|
| Fonctions admin présentes | `POST /rest/v1/rpc/assert_owner` → `401 42501 permission denied` (et non `404 PGRST202`) | présentes |
| `assert_owner()` sans clause `aal2` ? | aucun accès à `pg_proc` (pas de clé d'administration) ; **l'app reçoit des refus `mfa_required`/`aal2`** sur les écrans d'administration | **45 non appliquée** |
| `story_replies` (46) | `404 PGRST205` | absente |
| `founder_invitations.invited_user_id` (47) | `400 42703` | absente |
| `profiles.show_last_seen` / `show_online_status` (48) | `400 42703` | absentes |
| `owner_recovery_codes` (48) | `404 PGRST205` | absente |
| `founder_overview()` joignable en anonyme | `POST rpc/founder_overview` → `200` avec la clé publique | **à durcir** (inclus dans la 48) |

## 3. Ce qui reste à faire, et comment (sans SQL à coller)

```bash
python3 ci/deploy-migrations.py 45 48
```

- transaction unique, `ON_ERROR_STOP`, refus des instructions destructrices ;
- `45` retire l'obligation de 2FA (6 objets), `48` rattrape le schéma + durcit `founder_overview` ;
- vérification embarquée dans chaque fichier, rollback fourni, audit de schéma automatique ensuite.

Il manque **une autorisation d'accès** : ni la chaîne PostgreSQL ni la clé d'administration du
projet ne sont disponibles dans cet environnement (connecteur Supabase authentifié sur une autre
organisation ; secrets GitHub limités aux quatre clés Apple ; jeton GitHub en scope `repo`).

## 4. Ce que l'application fait sans cette migration

- Aucun écran n'impose la 2FA ; aucun code universel n'est utilisé.
- Face ID / code iPhone peut verrouiller l'Espace fondateur (facultatif, révocable, lié au compte
  et à l'appareil). Il **ne remplace pas** la vérification serveur : le JWT et les politiques RLS
  restent seuls autorisants.
- Si le serveur refuse (`mfa_required`), l'écran l'explique et propose soit l'activation de la 2FA,
  soit la migration 45 — sans jamais prétendre que l'action a réussi.

## 5. Tentative directe sur le bon projet (2026-11-28)

Le connecteur Supabase expose bien un outil d'exécution SQL acceptant explicitement
`project_ref`. Appel en **lecture seule** sur `konpsvqdyqrbmcfefabu` :

```
403 — Supabase refused access to this project. Read list_projects to find projects
available to the connected account.
```

Le compte connecté n'a donc pas de droit sur l'organisation propriétaire de NovaMeet V2 ;
`list_projects` ne renvoie que `xhievcvwjbioevrgfnqk` (organisation `tklcyalrbfgvnxpkogqf`).
Aucune autre tentative n'a été faite, et surtout **aucune écriture** n'a été tentée.

Pour débloquer : donner au compte Supabase connecté l'accès à l'organisation du projet
`konpsvqdyqrbmcfefabu` (ou ajouter un jeton d'accès en secret de dépôt), puis lancer
`python3 ci/deploy-migrations.py 45 48`.

## 6. Validation locale (PostgreSQL 17)

Voir `ci/local-pg/RESULTATS.md` : les migrations 45 et 48 ont été rejouées sur un schéma
répliqué. La 45 fait passer 10 contrôles d'accès de l'échec au succès sans jamais autoriser un
non-OWNER ; la 48 s'applique sans erreur et son durcissement a été corrigé (révocation de
`PUBLIC`, pas seulement `anon`).
