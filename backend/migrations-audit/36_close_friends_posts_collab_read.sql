-- 36: close_friends visibility for posts + accepted collaborators readable by post viewers.
-- Stories already accept 'close_friends' (CHECK + RLS). Posts did not: extend the CHECK
-- and teach can_view_content() the new value, without changing public/friends/private rules.

alter table public.posts
  drop constraint if exists posts_visibility_check;
alter table public.posts
  add constraint posts_visibility_check
  check (visibility in ('public','friends','close_friends','private'));

create or replace function public.can_view_content(owner uuid, vis text)
 returns boolean
 language sql
 stable
 security definer
 set search_path to 'public'
as $function$
  select case
    when public.acting_uid() is null then false
    when owner = public.acting_uid() then true
    when vis = 'private' then false
    when public.is_blocked_between(owner, public.acting_uid()) then false
    when vis = 'close_friends' then exists (
      select 1 from public.close_friends cf
      where cf.owner_id = owner and cf.friend_id = public.acting_uid())
    when vis = 'public' and not coalesce((select is_private from public.profiles where id = owner), false) then true
    else public.are_friends(owner, public.acting_uid())
  end;
$function$;

-- Accepted collaborators appear in a post header (« @auteur et @coauteur »): anyone who
-- may already see the post may read the accepted collaborator rows (pending/declined stay
-- visible only to the author and the invited user, per the existing policy).
drop policy if exists "collab readable accepted viewers" on public.post_collaborators;
create policy "collab readable accepted viewers"
  on public.post_collaborators for select
  using (
    status = 'accepted'
    and exists (
      select 1 from public.posts p
      where p.id = post_collaborators.post_id
        and public.can_view_content(p.user_id, p.visibility)
    )
  );
