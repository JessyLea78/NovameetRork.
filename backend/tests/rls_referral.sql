/* Transactional tests for migration 20 (everything rolled back by the final RAISE). */
DO $t$
DECLARE o uuid := 'efc1b1a7-6cd7-476f-b095-d97fac0a4dfd'; a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
 res text := ''; r jsonb;
BEGIN
 INSERT INTO auth.users(id,aud,role,email,email_confirmed_at,created_at) VALUES
  (a,'authenticated','authenticated','qa-ref-a@example.test',now(),now()),
  (b,'authenticated','authenticated','qa-ref-b@example.test',now(),now()),
  (c,'authenticated','authenticated','qa-ref-c@example.test',now(),now() - interval '3 days');
 UPDATE profiles SET username = 'qa_ref_' || CASE id WHEN a THEN 'a' WHEN b THEN 'b' ELSE 'c' END WHERE id IN (a,b,c);
 SET LOCAL ROLE authenticated;
 -- owner (aal2)
 PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated','aal','aal2')::text, true);
 PERFORM claim_owner();
 -- 1 new account b registers via @qa_ref_a -> pending
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 r := register_referral_by_username('@qa_ref_a');
 res := res || CASE WHEN r->>'ok'='true' AND r->>'reason'='pending' THEN 'ok1 ' ELSE 'FAIL1('||coalesce(r->>'reason','?')||') ' END;
 -- 2 second registration refused (one referral per account)
 r := register_referral_by_username('qa_ref_a');
 res := res || CASE WHEN r->>'reason'='already_registered' THEN 'ok2 ' ELSE 'FAIL2('||coalesce(r->>'reason','?')||') ' END;
 -- 3 own code refused
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 r := register_referral_by_username('qa_ref_a');
 res := res || CASE WHEN r->>'reason'='own_code' THEN 'ok3 ' ELSE 'FAIL3('||coalesce(r->>'reason','?')||') ' END;
 -- 4 unknown username refused
 r := register_referral_by_username('personne_inexistante');
 res := res || CASE WHEN r->>'reason'='not_found' THEN 'ok4 ' ELSE 'FAIL4('||coalesce(r->>'reason','?')||') ' END;
 -- 5 anti-fraud: account older than 2 days cannot register a referral
 PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated','aal','aal1')::text, true);
 r := register_referral_by_username('qa_ref_a');
 res := res || CASE WHEN r->>'reason'='account_too_old' THEN 'ok5 ' ELSE 'FAIL5('||coalesce(r->>'reason','?')||') ' END;
 -- 6 stats for referrer a: 1 pending, history carries username + status
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 r := referral_stats();
 res := res || CASE WHEN (r->>'pending')::int=1 AND (r->>'total')::int=1
   AND (r->'history'->0->>'username')='qa_ref_b' AND (r->'history'->0->>'status')='pending'
   THEN 'ok6 ' ELSE 'FAIL6 ' END;
 -- 7 non-owner cannot validate
 BEGIN PERFORM set_referral_status(b,'validated','test'); res := res||'FAIL7 '; EXCEPTION WHEN OTHERS THEN res := res||'ok7 '; END;
 -- 8 OWNER (aal2) validates with reason; stats reflect it
 PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated','aal','aal2')::text, true);
 PERFORM set_referral_status(b,'validated','Compte vérifié par l’OWNER (test)');
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 r := referral_stats();
 res := res || CASE WHEN (r->>'validated')::int=1 AND (r->>'pending')::int=0
   AND (r->'history'->0->>'status_reason') LIKE 'Compte vérifié%' THEN 'ok8 ' ELSE 'FAIL8 ' END;
 -- 9 stranger sees no history of others
 PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated','aal','aal1')::text, true);
 r := referral_stats();
 res := res || CASE WHEN (r->>'total')::int=0 THEN 'ok9 ' ELSE 'FAIL9 ' END;
 RESET ROLE;
 RAISE EXCEPTION 'RESULT: %', res;
END $t$;
