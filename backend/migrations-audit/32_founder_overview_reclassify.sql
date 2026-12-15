-- 32 : aperçu fondateurs, stats réseau OWNER, reclassement thématique (additif, rollback en bas)
create table if not exists public.editorial_reclassification_log(
  post_id uuid primary key, old_visibility text, old_show_on_profile boolean,
  reason text, created_at timestamptz default now());
alter table public.editorial_reclassification_log enable row level security;

create or replace function public.founder_overview() returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare members int; taken boolean;
begin
  select count(*) into members from app_roles where founder_number is not null;
  select exists(select 1 from app_roles where founder_number=2) into taken;
  return jsonb_build_object('capacity',100,'members',members,'reserved_personal_taken',taken,
    'remaining', greatest(100 - members - (case when taken then 0 else 1 end),0));
end $$;
grant execute on function public.founder_overview() to authenticated;

create or replace function public.owner_network_stats(p_days int default 30) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare since date := current_date - greatest(p_days,1) + 1; ids uuid[];
begin
  if not public.is_owner(auth.uid()) then raise exception 'forbidden' using errcode='42501'; end if;
  select array_agg(id) into ids from profiles where id=auth.uid() or managed_by=auth.uid();
  return jsonb_build_object(
   'profiles', coalesce(array_length(ids,1),0),
   'posts', (select count(*) from posts where user_id=any(ids)),
   'views', coalesce((select sum(v.views) from post_view_days v join posts p on p.id=v.post_id where p.user_id=any(ids) and v.day>=since),0),
   'profile_visits', (select count(*) from profile_visits where profile_id=any(ids) and day>=since),
   'followers', (select count(*) from follows where following_id=any(ids)),
   'likes', (select count(*) from likes l join posts p on p.id=l.post_id where p.user_id=any(ids) and l.created_at>=since),
   'comments', (select count(*) from comments c join posts p on p.id=c.post_id where p.user_id=any(ids) and c.created_at>=since),
   'shares', (select count(*) from post_shares s join posts p on p.id=s.post_id where p.user_id=any(ids) and s.day>=since));
end $$;
grant execute on function public.owner_network_stats(int) to authenticated;

-- Reclassement : photos hors thème masquées (non supprimées), journalisées.
with cand as (
  select p.id, p.visibility, p.show_on_profile, u.username,
         coalesce(p.source_url,'')||' '||coalesce(p.media_url,'') s
  from posts p join profiles u on u.id=p.user_id
  where p.kind='photo' and u.is_editorial and p.visibility='public'),
bad as (
  select id, visibility, show_on_profile,
   case
    when username<>'novameet.official' and s ~* 'christmas|tree_lights|bubble_light|_lights_' then 'noel_hors_theme'
    when username='nova.funny' and s !~* 'cat|goat|potato|dog|kitten|monkey|funny|meme' then 'funny_hors_theme'
    when username='nova.fashion' and s !~* 'dress|gown|runway|fashion|sandal|boot|wedding' then 'fashion_hors_theme'
    when username='nova.food' and s ~* 'HKCEC|street|cities|lexington|burczynski|avenue|israel' then 'food_hors_theme'
    when username='nova.animals' and s !~* 'zebra|giraffe|lion|rhino|chameleon|turtle|tortoise|wildebeest|gnu|vulture|warthog|toucan|elephant|bird|monkey|leopard|cheetah|hippo|antelope|impala|buffalo' then 'animals_hors_theme'
    when username='nova.music' and s ~* 'viola_tricolor|saint_francis' then 'music_hors_theme'
   end reason from cand)
, ins as (
  insert into editorial_reclassification_log(post_id,old_visibility,old_show_on_profile,reason)
  select id,visibility,show_on_profile,reason from bad where reason is not null
  on conflict do nothing returning post_id)
update posts set visibility='private', show_on_profile=false where id in (select post_id from ins);
-- ROLLBACK:
-- update posts p set visibility=l.old_visibility, show_on_profile=l.old_show_on_profile from editorial_reclassification_log l where l.post_id=p.id;
-- drop function founder_overview(); drop function owner_network_stats(int);
