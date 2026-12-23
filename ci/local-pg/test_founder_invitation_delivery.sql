-- Disposable integration test for migration 55. Never points at Supabase.
\set ON_ERROR_STOP on

ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS username text;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS display_name text;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS first_name text;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS last_name text;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS avatar_url text;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS is_verified boolean NOT NULL DEFAULT false;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS is_editorial boolean NOT NULL DEFAULT false;

ALTER TABLE public.app_roles ADD CONSTRAINT app_roles_founder_number_key UNIQUE(founder_number);
ALTER TABLE public.app_roles ADD CONSTRAINT app_roles_founder_number_check CHECK(founder_number BETWEEN 1 AND 100);
CREATE TABLE IF NOT EXISTS public.posts(user_id uuid);
CREATE TABLE IF NOT EXISTS public.reports(target_user_id uuid);
CREATE TABLE IF NOT EXISTS public.user_suspensions(user_id uuid, lifted_at timestamptz);
CREATE TABLE public.founder_invitations(
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), token_hash bytea NOT NULL UNIQUE,
  note text, created_by uuid NOT NULL REFERENCES auth.users(id), created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL DEFAULT now()+interval '30 days',
  used_by uuid REFERENCES auth.users(id), used_at timestamptz, revoked_at timestamptz,
  refused_reason text);
ALTER TABLE public.notifications ADD CONSTRAINT notifications_kind_check CHECK(kind = ANY(ARRAY[
  'follow','like','comment','mention','message','story','live','invite','call','world','match',
  'founder_welcome','live_cohost','collab_invite','collab_response','channel_post']));

CREATE OR REPLACE FUNCTION public.assert_owner() RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_owner(auth.uid()) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
END $$;

CREATE OR REPLACE FUNCTION public.notify_founder_welcome() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF NEW.role='founder' THEN
    INSERT INTO public.notifications(user_id, actor_id, kind, body)
    VALUES(NEW.user_id, NULL, 'founder_welcome', 'welcome fixture');
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER app_roles_founder_welcome AFTER INSERT ON public.app_roles
FOR EACH ROW EXECUTE FUNCTION public.notify_founder_welcome();

INSERT INTO auth.users(id,email,created_at) VALUES
 ('11111111-1111-1111-1111-111111111111','owner@test.invalid',now()),
 ('22222222-2222-2222-2222-222222222222','one@test.invalid',now()),
 ('33333333-3333-3333-3333-333333333333','two@test.invalid',now()),
 ('44444444-4444-4444-4444-444444444444','race-a@test.invalid',now()),
 ('55555555-5555-5555-5555-555555555555','race-b@test.invalid',now()),
 ('66666666-6666-6666-6666-666666666666','non-owner@test.invalid',now()),
 ('77777777-7777-7777-7777-777777777777','race-create@test.invalid',now());
INSERT INTO public.profiles(id,username,display_name,first_name,last_name) VALUES
 ('11111111-1111-1111-1111-111111111111','owner','Owner','Nova','Owner'),
 ('22222222-2222-2222-2222-222222222222','member_one','Member One','Jean','Dupont'),
 ('33333333-3333-3333-3333-333333333333','member_two','Member Two','Amina','Martin'),
 ('44444444-4444-4444-4444-444444444444','race_a','Race A','Race','Alpha'),
 ('55555555-5555-5555-5555-555555555555','race_b','Race B','Race','Beta'),
 ('66666666-6666-6666-6666-666666666666','not_owner','Not Owner','Non','Owner'),
 ('77777777-7777-7777-7777-777777777777','race_create','Race Create','Race','Create');
INSERT INTO public.app_roles(user_id,role,founder_number)
VALUES('11111111-1111-1111-1111-111111111111','owner',1);
INSERT INTO public.founder_invitations(created_by,token_hash,note,revoked_at)
SELECT '11111111-1111-1111-1111-111111111111', decode(md5('historical-'||n::text),'hex'),
       'historical-cancelled-'||n::text, now()
FROM generate_series(1,13) AS gs(n);

\ir ../../backend/migrations-audit/55_founder_invitation_delivery.sql

CREATE OR REPLACE FUNCTION pg_temp.expect(p_name text, p_ok boolean)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAIL: %',p_name; END IF;
  RAISE NOTICE 'PASS: %',p_name;
END $$;

SELECT set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false);
SELECT set_config('request.jwt.claim.role','authenticated',false);
SELECT public.create_founder_invitation_for_user('22222222-2222-2222-2222-222222222222','note test') AS invite_one \gset
SELECT public.create_founder_invitation_for_user('33333333-3333-3333-3333-333333333333',NULL) AS invite_two \gset
SELECT public.create_founder_invitation_for_user('44444444-4444-4444-4444-444444444444',NULL) AS invite_race_a \gset
SELECT public.create_founder_invitation_for_user('55555555-5555-5555-5555-555555555555',NULL) AS invite_race_b \gset
SELECT set_config('test.invite_one', :'invite_one', false);
SELECT set_config('test.invite_two', :'invite_two', false);
SELECT set_config('test.invite_race_a', :'invite_race_a', false);
SELECT set_config('test.invite_race_b', :'invite_race_b', false);

DO $test$
DECLARE before_referrals bigint;
BEGIN
  SELECT count(*) INTO before_referrals FROM public.referrals;
  PERFORM pg_temp.expect('13 historical cancelled invitations stay cancelled and unchanged',
    (SELECT count(*)=13 FROM public.founder_invitations WHERE note LIKE 'historical-cancelled-%' AND revoked_at IS NOT NULL)
    AND NOT EXISTS(SELECT 1 FROM public.notifications WHERE kind='founder_invitation'
      AND founder_invitation_id IN (SELECT id FROM public.founder_invitations WHERE note LIKE 'historical-cancelled-%')));
  PERFORM pg_temp.expect('one targeted invitation row is tied to exact selected user',
    (SELECT invited_user_id='22222222-2222-2222-2222-222222222222' AND created_by='11111111-1111-1111-1111-111111111111'
     FROM public.founder_invitations WHERE id=current_setting('test.invite_one')::uuid));
  PERFORM pg_temp.expect('targeted invitation creates exactly one in-app notification',
    (SELECT count(*)=1 FROM public.notifications WHERE user_id='22222222-2222-2222-2222-222222222222'
       AND kind='founder_invitation' AND founder_invitation_id=current_setting('test.invite_one')::uuid));
  PERFORM pg_temp.expect('invitation and notification do not write the referral ledger',
    (SELECT count(*) FROM public.referrals)=before_referrals);
  PERFORM pg_temp.expect('OWNER search matches first/last name',
    (SELECT count(*)=1 FROM public.owner_search_users('Jean Dupont',0) WHERE id='22222222-2222-2222-2222-222222222222'));
  PERFORM pg_temp.expect('OWNER search matches username and UUID fragment',
    (SELECT count(*)=1 FROM public.owner_search_users('@member_one',0) WHERE id='22222222-2222-2222-2222-222222222222')
    AND (SELECT count(*)=1 FROM public.owner_search_users('22222222',0) WHERE id='22222222-2222-2222-2222-222222222222'));
END $test$;

-- A single active invitation per recipient is enforced under a target-scoped advisory lock.
DO $test$
DECLARE msg text;
BEGIN
  BEGIN
    PERFORM public.create_founder_invitation_for_user('22222222-2222-2222-2222-222222222222',NULL);
    RAISE EXCEPTION 'test expected invitation_deja_active';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT;
    IF msg <> 'invitation_deja_active' THEN RAISE; END IF;
  END;
  PERFORM pg_temp.expect('duplicate active targeted invitation is rejected',
    (SELECT count(*)=1 FROM public.founder_invitations WHERE invited_user_id='22222222-2222-2222-2222-222222222222' AND used_at IS NULL));
END $test$;

-- Recipient sees only their own invitation, can mark it seen, and acceptance allocates #002.
SELECT set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',false);
DO $test$
DECLARE rows_count bigint; num integer;
BEGIN
  SELECT count(*) INTO rows_count FROM public.my_founder_invitations_v2() WHERE id=current_setting('test.invite_one')::uuid AND statut='en_attente' AND unread;
  PERFORM pg_temp.expect('recipient inbox returns the bound invitation as unread/pending', rows_count=1);
  PERFORM public.mark_founder_invitation_seen_v2(current_setting('test.invite_one')::uuid);
  PERFORM pg_temp.expect('viewed action changes only the target invitation',
    (SELECT viewed_at IS NOT NULL FROM public.founder_invitations WHERE id=current_setting('test.invite_one')::uuid));
  num := (public.accept_founder_invitation_v2(current_setting('test.invite_one')::uuid)->>'founder_number')::integer;
  PERFORM pg_temp.expect('acceptance gives the target the lowest next number', num=2
    AND EXISTS(SELECT 1 FROM public.app_roles WHERE user_id='22222222-2222-2222-2222-222222222222' AND founder_number=2));
  PERFORM pg_temp.expect('acceptance consumes invitation and notifies OWNER exactly once',
    (SELECT used_by='22222222-2222-2222-2222-222222222222' AND used_at IS NOT NULL FROM public.founder_invitations WHERE id=current_setting('test.invite_one')::uuid)
    AND (SELECT count(*)=1 FROM public.notifications WHERE user_id='11111111-1111-1111-1111-111111111111'
       AND kind='founder_accepted' AND founder_invitation_id=current_setting('test.invite_one')::uuid));
END $test$;

-- Wrong account cannot read/respond to another member's invitation; no data is consumed.
SELECT set_config('request.jwt.claim.sub','66666666-6666-6666-6666-666666666666',false);
DO $test$
DECLARE msg text;
BEGIN
  BEGIN PERFORM public.accept_founder_invitation_v2(current_setting('test.invite_two')::uuid);
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; END;
  PERFORM pg_temp.expect('wrong recipient is denied acceptance', msg='invitation_reservee'
    AND (SELECT used_at IS NULL FROM public.founder_invitations WHERE id=current_setting('test.invite_two')::uuid));
END $test$;

-- The exact recipient can refuse; the invitation remains historical and no referral is added.
SELECT set_config('request.jwt.claim.sub','33333333-3333-3333-3333-333333333333',false);
SELECT public.refuse_founder_invitation_v2(current_setting('test.invite_two')::uuid,'pas maintenant');
DO $test$
BEGIN
  PERFORM pg_temp.expect('refusal is persisted and not marked used',
    (SELECT refused_at IS NOT NULL AND used_at IS NULL
       AND refused_reason = 'pas maintenant'
     FROM public.founder_invitations WHERE id=current_setting('test.invite_two')::uuid));
  PERFORM pg_temp.expect('refusal notifies OWNER once and remains unrelated to referrals',
    (SELECT count(*)=1 FROM public.notifications WHERE user_id='11111111-1111-1111-1111-111111111111'
      AND kind='founder_refused' AND founder_invitation_id=current_setting('test.invite_two')::uuid)
    AND NOT EXISTS(SELECT 1 FROM public.referrals WHERE referred_id='33333333-3333-3333-3333-333333333333'));
END $test$;

-- The client wrapper reports success only after checking the exact in-app notification row.
SELECT set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false);
SELECT public.create_founder_invitation_for_user_v2('33333333-3333-3333-3333-333333333333','wrapper verification') AS delivery \gset
SELECT set_config('test.delivery', :'delivery', false);
DO $test$
DECLARE result jsonb := current_setting('test.delivery')::jsonb;
BEGIN
  PERFORM pg_temp.expect('v2 result includes invitation and notification IDs only after exact inbox row exists',
    (result->>'in_app_notification_created')::boolean
    AND EXISTS(SELECT 1 FROM public.notifications WHERE id=(result->>'notification_id')::uuid
      AND user_id='33333333-3333-3333-3333-333333333333' AND kind='founder_invitation'
      AND founder_invitation_id=(result->>'invitation_id')::uuid));
END $test$;

-- Non-OWNER cannot create an invitation; target rows and notifications remain untouched.
SELECT set_config('request.jwt.claim.sub','66666666-6666-6666-6666-666666666666',false);
DO $test$
DECLARE msg text;
BEGIN
  BEGIN PERFORM public.create_founder_invitation_for_user('77777777-7777-7777-7777-777777777777',NULL);
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; END;
  PERFORM pg_temp.expect('non-OWNER exact RPC creation is denied', msg='forbidden'
    AND NOT EXISTS(SELECT 1 FROM public.founder_invitations WHERE invited_user_id='77777777-7777-7777-7777-777777777777'));
  msg := NULL;
  BEGIN PERFORM public.create_founder_invitation_for_user_v2('77777777-7777-7777-7777-777777777777',NULL);
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; END;
  PERFORM pg_temp.expect('non-OWNER cannot bypass authorization through delivery wrapper', msg='forbidden'
    AND NOT EXISTS(SELECT 1 FROM public.founder_invitations WHERE invited_user_id='77777777-7777-7777-7777-777777777777'));
END $test$;

-- Keep IDs for the shell concurrency phase.
\echo invite_race_a :invite_race_a
\echo invite_race_b :invite_race_b
