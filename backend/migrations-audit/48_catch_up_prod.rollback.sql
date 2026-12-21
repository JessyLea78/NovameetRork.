-- Rollback de la migration 48. Aucune donnée métier n'est touchée par la 48, mais le
-- rollback supprime les objets qu'elle crée : à n'exécuter qu'en connaissance de cause.
begin;

drop function if exists public.owner_2fa_recovery_consume(text);
drop function if exists public.owner_2fa_recovery_generate();
drop function if exists public.owner_2fa_recovery_status();
drop table if exists public.owner_recovery_codes;

drop function if exists public.profile_activity(uuid[]);
drop function if exists public.set_activity_privacy(boolean, boolean);
alter table public.profiles drop column if exists show_last_seen;
alter table public.profiles drop column if exists show_online_status;

alter table public.posts   drop column if exists thumb_url;
alter table public.stories drop column if exists thumb_url;

drop function if exists public.create_founder_invitation_for_user(uuid, text);
drop function if exists public.owner_founder_invitations();
-- La définition d'origine de owner_founder_invitations (migration 16) doit alors être
-- rejouée à l'identique : elle n'est pas recopiée ici pour éviter toute divergence.
alter table public.founder_invitations drop column if exists invited_user_id;

drop table if exists public.story_replies;

commit;
