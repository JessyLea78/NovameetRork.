-- 33 : owner_network_stats expose post_views (compatible ProfileStats)
create or replace function public.owner_network_stats(p_days int default 30) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare since date := current_date - greatest(p_days,1) + 1; ids uuid[]; v bigint;
begin
  if not public.is_owner(auth.uid()) then raise exception 'forbidden' using errcode='42501'; end if;
  select array_agg(id) into ids from profiles where id=auth.uid() or managed_by=auth.uid();
  select coalesce(sum(v.views),0) into v from post_view_days v join posts p on p.id=v.post_id where p.user_id=any(ids) and v.day>=since;
  return jsonb_build_object(
   'profiles', coalesce(array_length(ids,1),0),
   'posts', (select count(*) from posts where user_id=any(ids)),
   'post_views', v,
   'profile_visits', (select count(*) from profile_visits where profile_id=any(ids) and day>=since),
   'followers', (select count(*) from follows where following_id=any(ids)),
   'likes', (select count(*) from likes l join posts p on p.id=l.post_id where p.user_id=any(ids) and l.created_at>=since),
   'comments', (select count(*) from comments c join posts p on p.id=c.post_id where p.user_id=any(ids) and c.created_at>=since),
   'shares', (select count(*) from post_shares s join posts p on p.id=s.post_id where p.user_id=any(ids) and s.day>=since));
end $$;
