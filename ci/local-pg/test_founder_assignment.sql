-- Isolated PostgreSQL 17 integration test for migration 53.
-- Run only on a disposable local database after ci/local-pg/bootstrap.sql.
-- This is not a production connection and writes only test fixtures locally.
\set ON_ERROR_STOP on

ALTER TABLE public.app_roles
  ADD CONSTRAINT app_roles_founder_number_key UNIQUE (founder_number);
ALTER TABLE public.app_roles
  ADD CONSTRAINT app_roles_founder_number_check CHECK (founder_number BETWEEN 1 AND 100);
ALTER TABLE public.app_roles
  ADD CONSTRAINT app_roles_role_check CHECK (role IN ('owner','founder'));

ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS username text;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS display_name text;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS avatar_url text;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS is_editorial boolean NOT NULL DEFAULT false;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now();

CREATE TABLE public.reports (target_user_id uuid);
CREATE TABLE public.user_suspensions (user_id uuid, lifted_at timestamptz);

CREATE TABLE public.founder_invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  created_by uuid,
  used_by uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION public.assert_owner() RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_owner(auth.uid()) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
END;
$$;

-- Reproduce the deployed pre-fix trigger so the migration must make direct grants silent.
CREATE OR REPLACE FUNCTION public.notify_founder_welcome() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF NEW.role = 'founder' THEN
    INSERT INTO public.notifications (user_id, actor_id, kind, body)
    VALUES (NEW.user_id, NULL, 'founder_welcome', 'welcome fixture');
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER app_roles_founder_welcome
  AFTER INSERT ON public.app_roles
  FOR EACH ROW EXECUTE FUNCTION public.notify_founder_welcome();

INSERT INTO auth.users(id,email,email_confirmed_at) VALUES
 ('11111111-1111-1111-1111-111111111111','owner.test@example.com',now()),
 ('22222222-2222-2222-2222-222222222222','number2.test@example.com',now()),
 ('44444444-4444-4444-4444-444444444444','number4.test@example.com',now()),
 ('55555555-5555-5555-5555-555555555555','already-founder.test@example.com',now()),
 ('33333333-3333-3333-3333-333333333333','member.test@example.com',now()),
 ('66666666-6666-6666-6666-666666666666','race-a.test@example.com',now()),
 ('77777777-7777-7777-7777-777777777777','race-b.test@example.com',now()),
 ('88888888-8888-8888-8888-888888888888','no-profile.test@example.com',now())
on conflict (id) do nothing;

INSERT INTO public.profiles(id,username,display_name,avatar_url,is_editorial) VALUES
 ('11111111-1111-1111-1111-111111111111','owner_keep','Owner Keep','https://example.test/o.png',false),
 ('22222222-2222-2222-2222-222222222222','member_two','Member Two','https://example.test/2.png',false),
 ('44444444-4444-4444-4444-444444444444','member_four','Member Four','https://example.test/4.png',false),
 ('55555555-5555-5555-5555-555555555555','already_founder','Already Founder','https://example.test/f.png',false),
 ('33333333-3333-3333-3333-333333333333','member_keep','Member Keep','https://example.test/m.png',false),
 ('66666666-6666-6666-6666-666666666666','race_a','Race A','https://example.test/a.png',false),
 ('77777777-7777-7777-7777-777777777777','race_b','Race B','https://example.test/b.png',false)
on conflict (id) do nothing;

-- Seed the already-taken #002 and #004 gaps, plus an already-founder account.
INSERT INTO public.app_roles(user_id,role,founder_number) VALUES
 ('11111111-1111-1111-1111-111111111111','owner',1),
 ('22222222-2222-2222-2222-222222222222','founder',2),
 ('44444444-4444-4444-4444-444444444444','founder',4),
 ('55555555-5555-5555-5555-555555555555','founder',5);

-- Apply the exact migration under test inside this disposable database.
\ir ../../backend/migrations-audit/53_direct_founder_assignment.sql

CREATE OR REPLACE FUNCTION pg_temp.expect(p_name text, p_ok boolean, p_detail text DEFAULT '')
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'FAIL: % %', p_name, p_detail;
  END IF;
  RAISE NOTICE 'PASS: % %', p_name, p_detail;
END;
$$;

SELECT set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false);
SELECT set_config('request.jwt.claim.role','authenticated',false);

-- Existing member, username/personal-data invariance, gap allocation, silent trigger,
-- no invitation side effect, and refreshed founder count/list source.
DO $test$
DECLARE
  assigned integer;
  profile_before jsonb;
  email_before text;
  notices_before bigint;
  invitations_before bigint;
  count_after bigint;
  list_number integer;
BEGIN
  SELECT to_jsonb(p) INTO profile_before FROM public.profiles p WHERE p.id='33333333-3333-3333-3333-333333333333';
  SELECT u.email INTO email_before FROM auth.users u WHERE u.id='33333333-3333-3333-3333-333333333333';
  SELECT count(*) INTO notices_before FROM public.notifications WHERE user_id='33333333-3333-3333-3333-333333333333';
  SELECT count(*) INTO invitations_before FROM public.founder_invitations;

  assigned := public.assign_personal_founder('33333333-3333-3333-3333-333333333333');

  PERFORM pg_temp.expect('selects the lowest free number when #002/#004 are occupied', assigned=3, assigned::text);
  PERFORM pg_temp.expect('existing account gets a founder role and the returned number',
    EXISTS (SELECT 1 FROM public.app_roles WHERE user_id='33333333-3333-3333-3333-333333333333' AND role='founder' AND founder_number=assigned));
  PERFORM pg_temp.expect('profile row is byte-for-byte unchanged',
    (SELECT to_jsonb(p) FROM public.profiles p WHERE p.id='33333333-3333-3333-3333-333333333333')=profile_before);
  PERFORM pg_temp.expect('account email remains unchanged',
    (SELECT u.email FROM auth.users u WHERE u.id='33333333-3333-3333-3333-333333333333')=email_before);
  PERFORM pg_temp.expect('direct assignment emits no founder-welcome notification',
    (SELECT count(*) FROM public.notifications WHERE user_id='33333333-3333-3333-3333-333333333333')=notices_before);
  PERFORM pg_temp.expect('direct assignment creates no invitation',
    (SELECT count(*) FROM public.founder_invitations)=invitations_before);
  SELECT count(*) INTO count_after FROM public.app_roles;
  PERFORM pg_temp.expect('counter source immediately includes the new founder', count_after=5, count_after::text);
  SELECT founder_number INTO list_number FROM public.app_roles WHERE user_id='33333333-3333-3333-3333-333333333333';
  PERFORM pg_temp.expect('founder-list source immediately contains the selected UUID and number', list_number=3, list_number::text);
  PERFORM pg_temp.expect('OWNER search finds a profile by display-name fragment',
    (SELECT count(*) FROM public.owner_search_users('Keep',0) s WHERE s.id='33333333-3333-3333-3333-333333333333')=1);
  PERFORM pg_temp.expect('OWNER search finds a profile by username',
    (SELECT count(*) FROM public.owner_search_users('member_keep',0) s WHERE s.id='33333333-3333-3333-3333-333333333333')=1);
  PERFORM pg_temp.expect('OWNER search finds a profile by UUID fragment',
    (SELECT count(*) FROM public.owner_search_users('33333333',0) s WHERE s.id='33333333-3333-3333-3333-333333333333')=1);
END;
$test$;

-- The role/number unique indexes still protect the table; an ordinary founder insert
-- (the invitation path's insert shape) still emits its existing welcome notification.
DO $test$
DECLARE before_count bigint; after_count bigint;
BEGIN
  SELECT count(*) INTO before_count FROM public.notifications WHERE user_id='66666666-6666-6666-6666-666666666666';
  INSERT INTO public.app_roles(user_id,role,founder_number)
  VALUES ('66666666-6666-6666-6666-666666666666','founder',6);
  SELECT count(*) INTO after_count FROM public.notifications WHERE user_id='66666666-6666-6666-6666-666666666666';
  PERFORM pg_temp.expect('welcome trigger remains active for non-direct founder insertion', after_count=before_count+1);
END;
$test$;

-- Already-founder rejection is explicit, with no second app_roles row or notification.
DO $test$
DECLARE message text; rows_before bigint; notices_before bigint;
BEGIN
  SELECT count(*) INTO rows_before FROM public.app_roles;
  SELECT count(*) INTO notices_before FROM public.notifications WHERE user_id='55555555-5555-5555-5555-555555555555';
  BEGIN
    PERFORM public.assign_personal_founder('55555555-5555-5555-5555-555555555555');
    RAISE EXCEPTION 'test expected already_founder';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS message = MESSAGE_TEXT;
    IF message <> 'already_founder' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.expect('already-founder account is rejected without duplicating role', (SELECT count(*) FROM public.app_roles)=rows_before);
  PERFORM pg_temp.expect('already-founder rejection emits no notification',
    (SELECT count(*) FROM public.notifications WHERE user_id='55555555-5555-5555-5555-555555555555')=notices_before);
END;
$test$;

-- A profile-less auth account is not treated as an eligible member.
DO $test$
DECLARE message text;
BEGIN
  BEGIN
    PERFORM public.assign_personal_founder('88888888-8888-8888-8888-888888888888');
    RAISE EXCEPTION 'test expected profile_not_found';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS message = MESSAGE_TEXT;
    IF message <> 'profile_not_found' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.expect('account without an existing member profile is rejected',
    NOT EXISTS (SELECT 1 FROM public.app_roles WHERE user_id='88888888-8888-8888-8888-888888888888'));
END;
$test$;

-- Non-OWNER authorization remains enforced even for a valid target.
DO $test$
DECLARE message text; state text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',true);
  BEGIN
    PERFORM public.assign_personal_founder('77777777-7777-7777-7777-777777777777');
    RAISE EXCEPTION 'test expected forbidden';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS message = MESSAGE_TEXT, state = RETURNED_SQLSTATE;
    IF state <> '42501' OR message <> 'forbidden' THEN RAISE; END IF;
  END;
  PERFORM set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',true);
  PERFORM pg_temp.expect('non-OWNER is denied and target remains unchanged',
    NOT EXISTS (SELECT 1 FROM public.app_roles WHERE user_id='77777777-7777-7777-7777-777777777777'));
END;
$test$;

-- Fill the complete founder-number space and verify the hard cap is graceful.
DELETE FROM public.app_roles;
INSERT INTO auth.users(id,email,email_confirmed_at)
SELECT ('90000000-0000-0000-0000-' || lpad(n::text,12,'0'))::uuid,
       'cap-' || n || '@example.test', now()
FROM generate_series(2,100) AS gs(n)
on conflict (id) do nothing;
INSERT INTO public.app_roles(user_id,role,founder_number)
SELECT CASE WHEN n=1 THEN '11111111-1111-1111-1111-111111111111'::uuid
            ELSE ('90000000-0000-0000-0000-' || lpad(n::text,12,'0'))::uuid END,
       CASE WHEN n=1 THEN 'owner' ELSE 'founder' END, n
FROM generate_series(1,100) AS gs(n);
INSERT INTO auth.users(id,email,email_confirmed_at)
VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','cap-target@example.test',now())
on conflict (id) do nothing;
INSERT INTO public.profiles(id,username,display_name,is_editorial)
VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','cap_target','Cap Target',false)
on conflict (id) do nothing;

DO $test$
DECLARE message text; state text;
BEGIN
  BEGIN
    PERFORM public.assign_personal_founder('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa');
    RAISE EXCEPTION 'test expected founders_full';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS message = MESSAGE_TEXT, state = RETURNED_SQLSTATE;
    IF message <> 'founders_full' OR state <> 'P0001' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.expect('100/100 cap rejects another assignment and preserves exactly 100 roles',
    (SELECT count(*) FROM public.app_roles)=100 AND NOT EXISTS (
      SELECT 1 FROM public.app_roles WHERE user_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'));
END;
$test$;

-- Atomic concurrency setup: the shell runner invokes the same RPC concurrently for
-- two distinct members and asserts it returns the two distinct next numbers 002/003.
DELETE FROM public.app_roles;
INSERT INTO public.app_roles(user_id,role,founder_number)
VALUES ('11111111-1111-1111-1111-111111111111','owner',1);
