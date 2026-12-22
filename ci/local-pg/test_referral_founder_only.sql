-- Local-only regression tests for migration 54. Run on a disposable PostgreSQL cluster.
ALTER TABLE auth.users ADD COLUMN IF NOT EXISTS raw_user_meta_data jsonb NOT NULL DEFAULT '{}'::jsonb;

-- Legacy migration-16 RPC and its pre-54 ACL, so the rollback can prove it restores them.
CREATE OR REPLACE FUNCTION public.register_referral(p_referrer uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF auth.uid() IS NULL OR p_referrer = auth.uid() THEN RETURN; END IF;
  IF NOT EXISTS (SELECT 1 FROM profiles WHERE id = p_referrer) THEN RETURN; END IF;
  IF (SELECT created_at FROM auth.users WHERE id = auth.uid()) < now() - interval '2 days' THEN RETURN; END IF;
  INSERT INTO referrals(referred_id, referrer_id) VALUES (auth.uid(), p_referrer) ON CONFLICT DO NOTHING;
END $$;
REVOKE ALL ON FUNCTION public.register_referral(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.register_referral(uuid) TO authenticated;

-- Recreate the exact pre-54 function definitions and ACLs before applying 54.
\i backend/migrations-audit/20_referral_stats.sql
\i backend/migrations-audit/50_founder_referral_board.sql
\i backend/migrations-audit/54_founder_referrals_only.sql

INSERT INTO auth.users(id,email,email_confirmed_at,created_at,raw_user_meta_data) VALUES
 ('11111111-1111-1111-1111-111111111111','owner@example.test',now(),now()-interval '90 days','{}'),
 ('22222222-2222-2222-2222-222222222222','founder002@example.test',now(),now()-interval '60 days','{}'),
 ('33333333-3333-3333-3333-333333333333','founder003@example.test',now(),now()-interval '50 days','{}'),
 ('44444444-4444-4444-4444-444444444444','ordinary@example.test',now(),now()-interval '20 days','{}'),
 ('55555555-5555-5555-5555-555555555555','old-account@example.test',now(),now()-interval '2 days','{}')
ON CONFLICT DO NOTHING;
INSERT INTO app_roles(user_id,role,founder_number) VALUES
 ('11111111-1111-1111-1111-111111111111','owner',1),
 ('22222222-2222-2222-2222-222222222222','founder',2),
 ('33333333-3333-3333-3333-333333333333','founder',3)
ON CONFLICT (user_id) DO UPDATE SET role=excluded.role, founder_number=excluded.founder_number;
INSERT INTO profiles(id,username,display_name) VALUES
 ('11111111-1111-1111-1111-111111111111','owneruser','Owner'),
 ('22222222-2222-2222-2222-222222222222','founder002','Founder 002'),
 ('33333333-3333-3333-3333-333333333333','founder003','Founder 003'),
 ('44444444-4444-4444-4444-444444444444','ordinaryuser','Ordinary'),
 ('55555555-5555-5555-5555-555555555555','olduser','Old user')
ON CONFLICT (id) DO UPDATE SET username=excluded.username, display_name=excluded.display_name;

CREATE OR REPLACE FUNCTION pg_temp.assert_true(label text, ok boolean, detail text DEFAULT '') RETURNS void
LANGUAGE plpgsql AS $$ BEGIN
  IF NOT coalesce(ok,false) THEN RAISE EXCEPTION 'FAIL: % (%).', label, detail; END IF;
  RAISE NOTICE 'PASS: % %', label, detail;
END $$;

-- Simulate the Supabase/PostgREST request context used by the rate limiter.
SELECT set_config('request.headers','{"cf-connecting-ip":"192.0.2.10"}',false);

DO $$
DECLARE
  intent_signup uuid;
  intent_self uuid;
  intent_a uuid;
  intent_b uuid;
  intent_f3 uuid;
  result jsonb;
  before_count integer;
  denied boolean;
  founder_total integer;
  owner_total integer;
  intent_count_before integer;
  rate_denied boolean;
  i integer;
BEGIN
  -- Link owner is resolved to an app_roles founder; ordinary and OWNER-only identities are rejected.
  intent_signup := (public.start_referral_intent('@Founder002')->>'intent_id')::uuid;
  PERFORM pg_temp.assert_true('01. link resolves case-insensitively to Founder 002',
    (SELECT referrer_id='22222222-2222-2222-2222-222222222222' FROM public.referral_intents WHERE id=intent_signup));
  PERFORM pg_temp.assert_true('02. opening a link creates no referral count',
    NOT EXISTS(SELECT 1 FROM public.referrals));

  -- Anonymous repeated RPCs are capped by founder + edge client subnet + 10-minute bucket.
  PERFORM set_config('request.headers','{"cf-connecting-ip":"198.51.100.77"}',true);
  SELECT count(*) INTO intent_count_before FROM public.referral_intents;
  FOR i IN 1..12 LOOP
    PERFORM public.start_referral_intent('founder003');
  END LOOP;
  rate_denied := false;
  BEGIN
    PERFORM public.start_referral_intent('founder003');
  EXCEPTION WHEN OTHERS THEN rate_denied := SQLERRM='too_many_intent_requests';
  END;
  PERFORM pg_temp.assert_true('02a. repeated intent creation is rate-limited at 12 per 10 minutes',
    rate_denied AND (SELECT count(*) FROM public.referral_intents)=intent_count_before+12);
  PERFORM set_config('request.headers','{"cf-connecting-ip":"198.51.100.23"}',true);
  rate_denied := false;
  BEGIN
    PERFORM public.start_referral_intent('founder003');
  EXCEPTION WHEN OTHERS THEN rate_denied := SQLERRM='too_many_intent_requests';
  END;
  PERFORM pg_temp.assert_true('02aa. changing host inside the same /24 does not evade the cap',rate_denied);
  PERFORM set_config('request.headers','{"cf-connecting-ip":"192.0.2.10"}',true);

  PERFORM set_config('request.headers','{"x-forwarded-for":"203.0.113.9"}',true);
  rate_denied := false;
  BEGIN
    PERFORM public.start_referral_intent('founder003');
  EXCEPTION WHEN OTHERS THEN rate_denied := SQLERRM='intent_rate_limit_unavailable';
  END;
  PERFORM pg_temp.assert_true('02b. untrusted X-Forwarded-For alone fails closed',rate_denied);
  PERFORM set_config('request.headers','{"cf-connecting-ip":"192.0.2.10"}',true);

  denied := false;
  BEGIN
    PERFORM public.start_referral_intent('ordinaryuser');
  EXCEPTION WHEN OTHERS THEN denied := SQLERRM='invalid_referrer';
  END;
  PERFORM pg_temp.assert_true('03. ordinary account cannot own a founder referral',denied);

  denied := false;
  BEGIN
    PERFORM public.start_referral_intent('ab');
  EXCEPTION WHEN OTHERS THEN denied := SQLERRM='invalid_referrer';
  END;
  PERFORM pg_temp.assert_true('03a. usernames shorter than the app minimum are rejected',denied);
  denied := false;
  BEGIN
    PERFORM public.start_referral_intent('bad-name');
  EXCEPTION WHEN OTHERS THEN denied := SQLERRM='invalid_referrer';
  END;
  PERFORM pg_temp.assert_true('03b. usernames outside the app character set are rejected',denied);

  PERFORM set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',true);
  denied := false;
  BEGIN
    PERFORM public.start_referral_intent('owneruser');
  EXCEPTION WHEN OTHERS THEN denied := SQLERRM='invalid_referrer';
  END;
  PERFORM pg_temp.assert_true('04. OWNER does not receive a default personal referral',denied);

  -- Self-referral is rejected even if a valid intent ID is somehow presented.
  intent_self := (public.start_referral_intent('founder002')->>'intent_id')::uuid;
  PERFORM set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',true);
  result := public.claim_referral_intent(intent_self);
  PERFORM pg_temp.assert_true('05. founder cannot claim their own link',result->>'reason'='own_code',result::text);

  -- An already existing auth.users account predates the server intent and cannot be attached.
  PERFORM set_config('request.jwt.claim.sub','',true);
  intent_a := (public.start_referral_intent('founder002')->>'intent_id')::uuid;
  PERFORM set_config('request.jwt.claim.sub','55555555-5555-5555-5555-555555555555',true);
  result := public.claim_referral_intent(intent_a);
  PERFORM pg_temp.assert_true('06. existing account cannot be counted after link click',result->>'reason'='account_precedes_intent',result::text);
  PERFORM pg_temp.assert_true('07. existing-account attempt wrote no referral',
    NOT EXISTS(SELECT 1 FROM public.referrals WHERE referred_id='55555555-5555-5555-5555-555555555555'));
  INSERT INTO auth.users(id,email,created_at,raw_user_meta_data)
  SELECT 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','replay@example.test',i.created_at+interval '2 seconds','{}'
  FROM public.referral_intents i WHERE i.id=intent_a;
  PERFORM set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',true);
  result := public.claim_referral_intent(intent_a);
  PERFORM pg_temp.assert_true('08. rejected account consumes the single-use intent',result->>'reason'='intent_already_used',result::text);
  PERFORM set_config('request.jwt.claim.sub','',true);

  -- Email/password path: intent is supplied in user metadata; trigger attributes at auth.users INSERT.
  PERFORM set_config('request.jwt.claim.sub','',true);
  INSERT INTO auth.users(id,email,created_at,raw_user_meta_data)
  SELECT '66666666-6666-6666-6666-666666666666','email-new@example.test',i.created_at+interval '1 second',
         jsonb_build_object('novameet_referral_intent',intent_signup::text)
  FROM public.referral_intents i WHERE i.id=intent_signup;
  PERFORM pg_temp.assert_true('09. actual auth.users signup writes one server attribution',
    (SELECT count(*)=1 FROM public.referrals WHERE referred_id='66666666-6666-6666-6666-666666666666'
       AND referrer_id='22222222-2222-2222-2222-222222222222'));
  PERFORM set_config('request.jwt.claim.sub','66666666-6666-6666-6666-666666666666',true);
  result := public.claim_referral_intent(intent_signup);
  PERFORM pg_temp.assert_true('10. trigger and post-auth retry are idempotent',result->>'ok'='true',result::text);

  -- OAuth path: two server intents predate the new user; exactly one can be redeemed.
  PERFORM set_config('request.jwt.claim.sub','',true);
  intent_a := (public.start_referral_intent('founder002')->>'intent_id')::uuid;
  intent_b := (public.start_referral_intent('founder003')->>'intent_id')::uuid;
  INSERT INTO auth.users(id,email,created_at,raw_user_meta_data,last_sign_in_at)
  SELECT '77777777-7777-7777-7777-777777777777','google-new@example.test',max(i.created_at)+interval '1 second','{}',now()
  FROM public.referral_intents i WHERE i.id IN (intent_a,intent_b);
  INSERT INTO auth.identities(user_id,provider,provider_id,last_sign_in_at)
  VALUES ('77777777-7777-7777-7777-777777777777','google','google-subject-777',now());
  PERFORM set_config('request.jwt.claim.sub','77777777-7777-7777-7777-777777777777',true);
  result := public.claim_referral_intent(intent_a);
  PERFORM pg_temp.assert_true('11. new Google account redeems pre-auth intent',result->>'ok'='true',result::text);
  result := public.claim_referral_intent(intent_a);
  PERFORM pg_temp.assert_true('11a. duplicate claim of the same intent is idempotent',result->>'reason'='already_claimed',result::text);
  result := public.claim_referral_intent(intent_b);
  PERFORM pg_temp.assert_true('12. same Google account cannot switch its founder',result->>'reason'='already_registered',result::text);
  PERFORM pg_temp.assert_true('13. first Google link owner remains unchanged',
    (SELECT referrer_id='22222222-2222-2222-2222-222222222222' FROM public.referrals WHERE referred_id='77777777-7777-7777-7777-777777777777'));
  PERFORM pg_temp.assert_true('13a. Google identity is counted as a confirmed signup',
    public.referral_signup_confirmed('77777777-7777-7777-7777-777777777777'));

  -- Apple signup follows the same post-auth intent redemption path.
  PERFORM set_config('request.jwt.claim.sub','',true);
  intent_f3 := (public.start_referral_intent('founder003')->>'intent_id')::uuid;
  INSERT INTO auth.users(id,email,created_at,raw_user_meta_data,last_sign_in_at)
  SELECT '88888888-8888-8888-8888-888888888888','apple-new@example.test',i.created_at+interval '1 second','{}',now()
  FROM public.referral_intents i WHERE i.id=intent_f3;
  INSERT INTO auth.identities(user_id,provider,provider_id,last_sign_in_at)
  VALUES ('88888888-8888-8888-8888-888888888888','apple','apple-subject-888',now());
  PERFORM set_config('request.jwt.claim.sub','88888888-8888-8888-8888-888888888888',true);
  result := public.claim_referral_intent(intent_f3);
  PERFORM pg_temp.assert_true('14. new Apple account is attributed to its exact link owner',
    result->>'ok'='true' AND (SELECT referrer_id='33333333-3333-3333-3333-333333333333' FROM public.referrals WHERE referred_id='88888888-8888-8888-8888-888888888888'),result::text);
  PERFORM pg_temp.assert_true('14a. Apple identity is counted as a confirmed signup',
    public.referral_signup_confirmed('88888888-8888-8888-8888-888888888888'));

  PERFORM set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',true);
  result := public.referral_stats();
  PERFORM pg_temp.assert_true('15. Founder 002 sees only their two accounts',(result->>'total')::int=2,result::text);
  result := public.founder_referral_board();
  PERFORM pg_temp.assert_true('16. Founder 002 board is per-account',(result->>'code')='founder002' AND (result->>'attributed')::int=2,result::text);

  PERFORM set_config('request.jwt.claim.sub','33333333-3333-3333-3333-333333333333',true);
  result := public.founder_referral_board();
  PERFORM pg_temp.assert_true('17. Founder 003 has an independent count',(result->>'code')='founder003' AND (result->>'attributed')::int=1,result::text);

  PERFORM set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',true);
  SELECT coalesce(sum(attributed),0)::int INTO owner_total FROM public.owner_referral_overview();
  PERFORM pg_temp.assert_true('18. OWNER global total is 3 without taking ownership',owner_total=3,owner_total::text);
  SELECT attributed INTO founder_total FROM public.owner_referral_overview() WHERE founder_number=2;
  PERFORM pg_temp.assert_true('19. OWNER row for Founder 002 is 2',founder_total=2,founder_total::text);
  PERFORM pg_temp.assert_true('20. OWNER itself has no personal founder board',
    NOT EXISTS(SELECT 1 FROM public.app_roles WHERE user_id='11111111-1111-1111-1111-111111111111' AND role='founder'));

  PERFORM set_config('request.jwt.claim.sub','44444444-4444-4444-4444-444444444444',true);
  denied := false;
  BEGIN
    PERFORM public.referral_stats();
  EXCEPTION WHEN OTHERS THEN denied := SQLERRM='founder_required';
  END;
  PERFORM pg_temp.assert_true('21. ordinary user cannot read founder statistics',denied);
  denied := false;
  BEGIN
    PERFORM public.founder_referral_board();
  EXCEPTION WHEN OTHERS THEN denied := SQLERRM='founder_required';
  END;
  PERFORM pg_temp.assert_true('22. ordinary user cannot read founder board',denied);

  -- Legacy client-side post-signup RPC cannot assign anything; direct writes remain revoked.
  result := public.register_referral_by_username('founder002');
  PERFORM pg_temp.assert_true('23. post-signup pseudo selection is a no-op',result->>'reason'='signup_intent_required');
  PERFORM pg_temp.assert_true('24. legacy UUID write RPC is revoked',
    NOT has_function_privilege('authenticated','public.register_referral(uuid)','EXECUTE'));
  PERFORM pg_temp.assert_true('25. clients cannot write the referral table',
    NOT has_table_privilege('authenticated','public.referrals','INSERT') AND
    NOT has_table_privilege('authenticated','public.referrals','UPDATE'));
  PERFORM pg_temp.assert_true('26. anonymous may mint link intents but cannot redeem them',
    has_function_privilege('anon','public.start_referral_intent(text)','EXECUTE') AND
    has_function_privilege('authenticated','public.claim_referral_intent(uuid)','EXECUTE') AND
    NOT has_function_privilege('anon','public.claim_referral_intent(uuid)','EXECUTE'));

  INSERT INTO auth.users(id,email,created_at,raw_user_meta_data) VALUES
    ('99999999-9999-9999-9999-999999999999','invalid-intent@example.test',now(),
     '{"novameet_referral_intent":"not-a-uuid"}'::jsonb);
  PERFORM pg_temp.assert_true('27. invalid referral metadata never blocks account creation',
    EXISTS(SELECT 1 FROM auth.users WHERE id='99999999-9999-9999-9999-999999999999') AND
    NOT EXISTS(SELECT 1 FROM public.referrals WHERE referred_id='99999999-9999-9999-9999-999999999999'));

  SELECT count(*)::int INTO before_count FROM public.referrals;
  PERFORM pg_temp.assert_true('28. exact created-account total; no clicks/downloads counted',before_count=3,before_count::text);
END $$;

-- Roll back only the intent machinery; prove existing referral rows remain untouched.
\i backend/migrations-audit/54_founder_referrals_only.rollback.sql
DO $$
DECLARE n integer; fn_source text; fn_config text;
BEGIN
  SELECT count(*) INTO n FROM public.referrals;
  PERFORM pg_temp.assert_true('29. rollback preserves all 3 referral rows',n=3,n::text);
  PERFORM pg_temp.assert_true('30. rollback removes referral intent table',to_regclass('public.referral_intents') IS NULL);
  PERFORM pg_temp.assert_true('30a. rollback removes rate-limit state',to_regclass('public.referral_intent_rate_limits') IS NULL);
  PERFORM pg_temp.assert_true('30b. rollback removes only the v54 auth trigger',
    NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='auth.users'::regclass
      AND tgname='novameet_attribute_referral_on_auth_signup_v54' AND NOT tgisinternal));

  SELECT p.prosrc, p.proconfig::text INTO fn_source, fn_config
  FROM pg_proc p JOIN pg_namespace ns ON ns.oid=p.pronamespace
  WHERE ns.nspname='public' AND p.proname='register_referral_by_username';
  PERFORM pg_temp.assert_true('31. rollback restores legacy username RPC body and search_path',
    fn_source ILIKE '%account_too_old%' AND fn_source ILIKE '%INSERT INTO referrals%' AND
    fn_config ILIKE '%search_path=public%');
  SELECT p.prosrc, p.proconfig::text INTO fn_source, fn_config
  FROM pg_proc p JOIN pg_namespace ns ON ns.oid=p.pronamespace
  WHERE ns.nspname='public' AND p.proname='referral_stats';
  PERFORM pg_temp.assert_true('32. rollback restores pre-54 referral_stats and its search_path',
    fn_source NOT ILIKE '%founder_required%' AND fn_config ILIKE '%search_path=public%');
  SELECT p.prosrc, p.proconfig::text INTO fn_source, fn_config
  FROM pg_proc p JOIN pg_namespace ns ON ns.oid=p.pronamespace
  WHERE ns.nspname='public' AND p.proname='founder_referral_board';
  PERFORM pg_temp.assert_true('33. rollback restores OWNER access and pg_temp-last board config',
    fn_source ILIKE '%role IN (''owner'',''founder'')%' AND fn_config ILIKE '%pg_temp%');
  PERFORM pg_temp.assert_true('34. rollback restores pre-54 client EXECUTE ACLs',
    has_function_privilege('authenticated','public.register_referral(uuid)','EXECUTE') AND
    has_function_privilege('authenticated','public.register_referral_by_username(text)','EXECUTE') AND
    has_function_privilege('authenticated','public.referral_stats()','EXECUTE') AND
    has_function_privilege('authenticated','public.founder_referral_board()','EXECUTE') AND
    NOT has_function_privilege('anon','public.register_referral_by_username(text)','EXECUTE'));
END $$;
