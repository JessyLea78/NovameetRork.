/* Transactional tests for 23_admin_center.sql (rolled back by the final RAISE).
   Real OWNER uuid is reused as JWT subject (already in app_roles) WITHOUT inserting it into auth.users.
   temp profiles are created by the auth.users trigger, so we UPDATE profiles, never INSERT. */
DO $t$
DECLARE
  owner uuid := 'efc1b1a7-6cd7-476f-b095-d97fac0a4dfd';
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid();
  sess uuid := gen_random_uuid(); sess2 uuid := gen_random_uuid();
  cert uuid; edpost uuid; apost uuid; edprof uuid;
  res text := ''; ov jsonb; n int;
BEGIN
  INSERT INTO auth.users(id,aud,role,email,email_confirmed_at) VALUES
    (a,'authenticated','authenticated','qa-admin-a@example.test',now()),
    (b,'authenticated','authenticated','qa-admin-b@example.test',now());
  -- fixtures as postgres (bypasses RLS/flag intake), all rolled back at the end
  INSERT INTO certification_requests(user_id, adult_confirmed) VALUES (a, true) RETURNING id INTO cert;
  INSERT INTO auth.sessions(id, user_id, created_at, updated_at, aal, user_agent)
    VALUES (sess, owner, now(), now(), 'aal1', 'test-session'), (sess2, owner, now(), now(), 'aal1', 'test-session-2');
  SELECT id INTO edprof FROM profiles WHERE is_editorial ORDER BY username LIMIT 1;
  INSERT INTO posts(user_id, kind, caption, publish_at) VALUES
    (edprof, 'photo', 'programmé test', now() + interval '1 day') RETURNING id INTO edpost;
  INSERT INTO posts(user_id, kind, caption) VALUES (a, 'photo', 'post test a') RETURNING id INTO apost;

  SET LOCAL ROLE authenticated;

  -- 1. Non-owner refused on every admin RPC
  PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal2')::text, true);
  BEGIN PERFORM owner_overview(); res:=res||'FAIL1 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok1 '; END;
  BEGIN PERFORM owner_search_users('',0); res:=res||'FAIL2 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok2 '; END;
  BEGIN PERFORM owner_user_detail(a); res:=res||'FAIL3 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok3 '; END;
  BEGIN PERFORM admin_suspend_user(b,'x'); res:=res||'FAIL4 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok4 '; END;
  BEGIN PERFORM admin_unsuspend_user(b); res:=res||'FAIL5 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok5 '; END;
  BEGIN PERFORM owner_founder_invitations(); res:=res||'FAIL6 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok6 '; END;
  BEGIN PERFORM owner_certification_requests(); res:=res||'FAIL7 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok7 '; END;
  BEGIN PERFORM admin_review_certification(cert,'approve'); res:=res||'FAIL8 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok8 '; END;
  BEGIN PERFORM owner_sessions(); res:=res||'FAIL9 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok9 '; END;
  BEGIN PERFORM owner_revoke_session(sess); res:=res||'FAIL10 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok10 '; END;
  BEGIN PERFORM owner_audit_log(); res:=res||'FAIL11 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok11 '; END;
  BEGIN PERFORM owner_scheduled_posts(NULL); res:=res||'FAIL12 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok12 '; END;
  BEGIN PERFORM admin_reschedule_post(edpost, now()+interval '2 days'); res:=res||'FAIL13 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok13 '; END;

  -- 2. OWNER without aal2 refused
  PERFORM set_config('request.jwt.claims', json_build_object('sub',owner,'role','authenticated','aal','aal1')::text, true);
  BEGIN PERFORM owner_overview(); res:=res||'FAIL14 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok14 '; END;
  BEGIN PERFORM owner_search_users('',0); res:=res||'FAIL15 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok15 '; END;
  BEGIN PERFORM owner_founder_invitations(); res:=res||'FAIL16 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok16 '; END;
  BEGIN PERFORM owner_certification_requests(); res:=res||'FAIL17 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok17 '; END;
  BEGIN PERFORM owner_sessions(); res:=res||'FAIL18 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok18 '; END;
  BEGIN PERFORM admin_suspend_user(b,'x'); res:=res||'FAIL19 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok19 '; END;
  BEGIN PERFORM owner_scheduled_posts(NULL); res:=res||'FAIL20 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok20 '; END;

  -- 3. OWNER aal2 OK
  PERFORM set_config('request.jwt.claims', json_build_object('sub',owner,'role','authenticated','aal','aal2')::text, true);
  BEGIN ov := owner_overview(); res:=res||CASE WHEN ov IS NOT NULL AND (ov->>'founders')::int>=1 THEN 'ok21 ' ELSE 'FAIL21 ' END;
    EXCEPTION WHEN OTHERS THEN res:=res||'FAIL21 '; END;
  SELECT count(*) INTO n FROM owner_search_users('',0);
  res:=res||CASE WHEN n>=1 THEN 'ok22 ' ELSE 'FAIL22 ' END;
  SELECT count(*) INTO n FROM owner_user_detail(a);
  res:=res||CASE WHEN n=1 THEN 'ok23 ' ELSE 'FAIL23 ' END;
  SELECT count(*) INTO n FROM owner_founder_invitations();
  res:=res||'ok24 '; -- empty list is a valid result
  SELECT count(*) INTO n FROM owner_certification_requests();
  res:=res||CASE WHEN n>=1 THEN 'ok25 ' ELSE 'FAIL25 ' END;
  SELECT count(*) INTO n FROM owner_sessions() WHERE id=sess;
  res:=res||CASE WHEN n=1 THEN 'ok26 ' ELSE 'FAIL26 ' END;
  SELECT count(*) INTO n FROM owner_audit_log();
  res:=res||'ok27 '; -- empty is valid (no audit rows for owner)
  SELECT count(*) INTO n FROM owner_scheduled_posts(NULL) WHERE id=edpost;
  res:=res||CASE WHEN n=1 THEN 'ok28 ' ELSE 'FAIL28 ' END;
  DECLARE diag timestamptz;
  BEGIN PERFORM admin_reschedule_post(edpost, now()+interval '3 days');
    SELECT publish_at INTO diag FROM owner_scheduled_posts(NULL) WHERE id=edpost;
    res:=res||CASE WHEN diag > now()+interval '2 days' THEN 'ok29 ' ELSE 'FAIL29(at='||coalesce(diag::text,'null')||',now='||now()::text||') ' END;
    EXCEPTION WHEN OTHERS THEN res:=res||'FAIL29(exc) '; END;
  BEGIN PERFORM admin_reschedule_post(apost, now()+interval '2 days'); res:=res||'FAIL30 '; -- non-official post refused
    EXCEPTION WHEN OTHERS THEN res:=res||'ok30 '; END;

  -- 4. Suspension enforced by RESTRICTIVE policies
  BEGIN PERFORM admin_suspend_user(a,'test modération');
    res:=res||CASE WHEN is_suspended(a) THEN 'ok31 ' ELSE 'FAIL31 ' END;
    EXCEPTION WHEN OTHERS THEN res:=res||'FAIL31 '; END;
  PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
  BEGIN INSERT INTO posts(user_id,kind,caption) VALUES (a,'photo','bloqué'); res:=res||'FAIL32 ';
    EXCEPTION WHEN OTHERS THEN res:=res||'ok32 '; END;
  PERFORM set_config('request.jwt.claims', json_build_object('sub',owner,'role','authenticated','aal','aal2')::text, true);
  BEGIN PERFORM admin_unsuspend_user(a);
    res:=res||CASE WHEN NOT is_suspended(a) THEN 'ok33 ' ELSE 'FAIL33 ' END;
    EXCEPTION WHEN OTHERS THEN res:=res||'FAIL33 '; END;
  PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
  BEGIN INSERT INTO posts(user_id,kind,caption) VALUES (a,'photo','autorisé après levée');
    res:=res||'ok34 '; EXCEPTION WHEN OTHERS THEN res:=res||'FAIL34 '; END;

  -- 5. Revoke own session (owner aal2)
  PERFORM set_config('request.jwt.claims', json_build_object('sub',owner,'role','authenticated','aal','aal2')::text, true);
  BEGIN PERFORM owner_revoke_session(sess2);
    res:=res||'ok35 '; EXCEPTION WHEN OTHERS THEN res:=res||'FAIL35 '; END;

  -- 6. Certification approve then revoke (LAST: the RPC switches jwt claims to service_role in-txn like migration 18)
  BEGIN PERFORM admin_review_certification(cert,'approve');
    PERFORM set_config('request.jwt.claims', json_build_object('sub',owner,'role','authenticated','aal','aal2')::text, true);
    res:=res||CASE WHEN (SELECT is_verified FROM profiles WHERE id=a) THEN 'ok36 ' ELSE 'FAIL36 ' END;
    EXCEPTION WHEN OTHERS THEN res:=res||'FAIL36 '; END;
  BEGIN PERFORM admin_review_certification(cert,'revoke');
    PERFORM set_config('request.jwt.claims', json_build_object('sub',owner,'role','authenticated','aal','aal2')::text, true);
    res:=res||CASE WHEN NOT (SELECT is_verified FROM profiles WHERE id=a)
                     AND (SELECT status FROM certification_requests WHERE id=cert)='rejected' THEN 'ok37 ' ELSE 'FAIL37 ' END;
    EXCEPTION WHEN OTHERS THEN res:=res||'FAIL37 '; END;

  RESET ROLE;
  -- verify sess2 really deleted by owner_revoke_session (now as postgres)
  SELECT count(*) INTO n FROM auth.sessions WHERE id=sess2;
  res:=res||CASE WHEN n=0 THEN 'ok38 ' ELSE 'FAIL38 ' END;
  SELECT count(*) INTO n FROM auth.sessions WHERE id=sess;
  res:=res||CASE WHEN n=1 THEN 'ok39 ' ELSE 'FAIL39 ' END; -- non-owner revoke attempt must not have deleted it

  RAISE EXCEPTION 'RESULT: %', res;
END $t$;
