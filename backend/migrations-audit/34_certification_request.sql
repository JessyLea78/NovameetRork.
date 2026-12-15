-- 34 : demande de certification (sans document), suivi, annulation, effacement RGPD.
-- Reste inactive tant que feature_flags.certification_intake = false.
create or replace function public.request_certification(p_adult boolean)
returns public.certification_requests
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); r public.certification_requests; aal text := coalesce(auth.jwt() ->> 'aal','aal1');
begin
  if me is null then raise exception 'not authenticated'; end if;
  if not coalesce((select enabled from feature_flags where key='certification_intake'), false) then
    raise exception 'certification_not_enabled' using errcode='42501';
  end if;
  if not coalesce(p_adult,false) then raise exception 'adult_required'; end if;
  if aal <> 'aal2' then raise exception 'mfa_required' using errcode='42501'; end if;
  if not exists (select 1 from auth.users where id=me and email_confirmed_at is not null) then
    raise exception 'email_not_confirmed' using errcode='42501';
  end if;
  if coalesce((select is_editorial from profiles where id=me), true) then
    raise exception 'editorial_cannot_certify' using errcode='42501';
  end if;
  if coalesce((select is_verified from profiles where id=me), false) then raise exception 'already_verified'; end if;
  if exists (select 1 from certification_requests where user_id=me and status='pending') then
    raise exception 'request_already_pending';
  end if;
  if (select count(*) from certification_requests where user_id=me and created_at > now() - interval '30 days') >= 3 then
    raise exception 'too_many_requests';
  end if;
  insert into certification_requests(user_id, status, adult_confirmed) values (me,'pending',true) returning * into r;
  return r;
end $$;
revoke all on function public.request_certification(boolean) from public, anon;
grant execute on function public.request_certification(boolean) to authenticated;

create or replace function public.cancel_certification_request(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  delete from certification_requests where id=p_id and user_id=auth.uid() and status='pending';
  if not found then raise exception 'certification_not_pending'; end if;
end $$;
revoke all on function public.cancel_certification_request(uuid) from public, anon;
grant execute on function public.cancel_certification_request(uuid) to authenticated;

-- RGPD : l'utilisateur efface ses demandes closes (refusées) ; les approuvées servent de preuve du badge.
create or replace function public.delete_my_rejected_certifications()
returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  delete from certification_requests where user_id=auth.uid() and status='rejected';
  get diagnostics n = row_count; return n;
end $$;
revoke all on function public.delete_my_rejected_certifications() from public, anon;
grant execute on function public.delete_my_rejected_certifications() to authenticated;
