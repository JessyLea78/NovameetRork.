# Validation locale des migrations OWNER (PostgreSQL 17, base répliquée)

Aucune connexion à la production n'est utilisée : le schéma minimal est reconstitué
(`bootstrap.sql`), l'état actuel de la production est reproduit (`pre45_prod_state.sql`,
fonctions avec la clause `aal2`), puis les migrations sont rejouées.

## Avant la migration 45 (état de la production aujourd'hui)

```
OWNER sans 2FA (aal1) -> assert_owner autorise        : ECHEC   mfa_required
OWNER avec 2FA (aal2) -> autorise                     : PASS
Membre (non OWNER) -> refuse 42501                    : PASS
Membre avec 2FA -> refuse quand meme                  : PASS
Anonyme -> refuse 42501                               : PASS
Certification en aal1 : pas de mfa_required           : ECHEC   mfa_required
RLS editorial : OWNER aal1 autorise / membre bloque   : ECHEC   owner=f
Aucune fonction OWNER ne mentionne aal                : ECHEC   4
Aucune politique RLS ne mentionne aal                 : ECHEC   2
```

C'est exactement le symptôme signalé (« Vérification en deux étapes requise ») : le refus vient
de la base, pas de l'application.

## Après la migration 45

```
OWNER sans 2FA (aal1) -> assert_owner autorise        : PASS
OWNER avec 2FA (aal2) -> autorise                     : PASS
Membre (non OWNER) -> refuse 42501                    : PASS
Membre avec 2FA -> refuse quand meme                  : PASS
Anonyme -> refuse 42501                               : PASS
Certification en aal1 : pas de mfa_required           : PASS
acting_uid OWNER en aal1 sur profil gere              : PASS
RLS editorial : OWNER aal1 autorise / membre bloque   : PASS   owner=t membre_bloque=t
Aucune fonction OWNER ne mentionne aal                : PASS   0
Aucune politique RLS ne mentionne aal                 : PASS   0
```

Le rôle OWNER reste la seule clé : un membre authentifié, même avec 2FA, est toujours refusé.

## Migration 48

Appliquée sur une base reproduisant les prérequis de production : **aucune erreur**, sa
vérification embarquée passe, et après application :

```
RLS story_replies = t | founder_invitations.invited_user_id = 1 | colonnes de
confidentialité = 2 | thumb_url (posts+stories) = 2 | owner_recovery_codes = 1
appel anonyme de founder_overview() = false
```

**Défaut trouvé et corrigé pendant cette validation** : le durcissement §6 révoquait seulement
`anon`. PostgreSQL accordant `EXECUTE` à `PUBLIC` par défaut, la fonction restait appelable sans
authentification (`anon=true` mesuré). La migration révoque désormais `public, anon` puis
ré-accorde à `authenticated` (`anon=false`, `authenticated=true` mesurés).

## Rollbacks

`45_...rollback.sql` et `48_...rollback.sql` s'exécutent sans erreur et rétablissent l'état
antérieur (objets supprimés, `aal2` de nouveau exigé par `assert_owner`).

## Rejouer

```bash
bash ci/local-pg/run.sh
```
