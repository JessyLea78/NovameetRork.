-- 42 — Date de naissance : saisie unique sécurisée puis verrouillage.
-- Un compte sans date peut la renseigner une seule fois (valeur plausible).
-- Ensuite, une modification ordinaire est refusée ; une erreur légitime passe par
-- une demande de correction examinée par l'OWNER (aucune date modifiée par cette migration).

create or replace function public.guard_birth_date()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.birth_date is not distinct from old.birth_date then
    return new;
  end if;
  if coalesce(auth.role(), '') = 'service_role' or public.is_owner(auth.uid()) then
    return new;
  end if;
  if old.birth_date is not null then
    raise exception 'birth_date_locked' using errcode = '42501';
  end if;
  if new.birth_date is null or new.birth_date > current_date - interval '13 years'
     or new.birth_date < date '1900-01-01' then
    raise exception 'birth_date_invalid' using errcode = '22023';
  end if;
  return new;
end $$;

drop trigger if exists private_profiles_birth_date_guard on public.private_profiles;
create trigger private_profiles_birth_date_guard
  before update of birth_date on public.private_profiles
  for each row execute function public.guard_birth_date();

create table if not exists public.birth_date_corrections (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  requested_date date not null,
  reason text not null check (char_length(reason) between 5 and 500),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);
alter table public.birth_date_corrections enable row level security;

drop policy if exists "bdc insert own" on public.birth_date_corrections;
create policy "bdc insert own" on public.birth_date_corrections
  for insert to authenticated
  with check (user_id = auth.uid() and status = 'pending'
              and requested_date between date '1900-01-01' and current_date);

drop policy if exists "bdc read own or owner" on public.birth_date_corrections;
create policy "bdc read own or owner" on public.birth_date_corrections
  for select to authenticated
  using (user_id = auth.uid() or public.is_owner(auth.uid()));

-- Une seule demande en attente par compte.
create unique index if not exists birth_date_corrections_one_pending
  on public.birth_date_corrections(user_id) where status = 'pending';

-- Décision OWNER : applique (ou rejette) une demande.
create or replace function public.review_birth_date_correction(p_id uuid, p_approve boolean)
returns void language plpgsql security definer set search_path = public as $$
declare r public.birth_date_corrections;
begin
  if not public.is_owner(auth.uid()) then
    raise exception 'owner_only' using errcode = '42501';
  end if;
  select * into r from public.birth_date_corrections where id = p_id and status = 'pending' for update;
  if not found then raise exception 'not_found'; end if;
  if p_approve then
    update public.private_profiles set birth_date = r.requested_date where id = r.user_id;
  end if;
  update public.birth_date_corrections
     set status = case when p_approve then 'approved' else 'rejected' end, reviewed_at = now()
   where id = p_id;
end $$;
revoke all on function public.review_birth_date_correction(uuid, boolean) from public, anon;
grant execute on function public.review_birth_date_correction(uuid, boolean) to authenticated;
