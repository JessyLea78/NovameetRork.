/* Transactional tests (everything rolled back by the final RAISE). No persistent account is created. */
DO $t$
DECLARE o uuid := gen_random_uuid(); a uuid := gen_random_uuid(); b uuid := gen_random_uuid();
 res text := ''; tok text; r jsonb; ok boolean;
BEGIN
 INSERT INTO auth.users(id,aud,role,email,email_confirmed_at) VALUES
  (o,'authenticated','authenticated','novameet.contact@gmail.com',now()),
  (a,'authenticated','authenticated','qa-a@example.test',now()),
  (b,'authenticated','authenticated','qa-b@example.test',now());
 SET LOCAL ROLE authenticated;
 -- 1 stranger cannot claim owner
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal2')::text, true);
 BEGIN PERFORM claim_owner(); res := res||'FAIL1 '; EXCEPTION WHEN OTHERS THEN res := res||'ok1 '; END;
 -- 2 owner email without aal2 refused
 PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated','aal','aal1')::text, true);
 BEGIN PERFORM claim_owner(); res := res||'FAIL2 '; EXCEPTION WHEN OTHERS THEN res := res||'ok2 '; END;
 -- 3 owner with aal2 ok
 PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated','aal','aal2')::text, true);
 r := claim_owner(); res := res || CASE WHEN r->>'role'='owner' THEN 'ok3 ' ELSE 'FAIL3 ' END;
 -- 4 non-owner cannot create invitation / flag
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal2')::text, true);
 BEGIN PERFORM create_founder_invitation('x'); res := res||'FAIL4 '; EXCEPTION WHEN OTHERS THEN res := res||'ok4 '; END;
 BEGIN PERFORM set_feature_flag('live',true); res := res||'FAIL5 '; EXCEPTION WHEN OTHERS THEN res := res||'ok5 '; END;
 -- 6 client cannot write roles directly
 BEGIN INSERT INTO app_roles(user_id,role,founder_number) VALUES (a,'owner',1); res := res||'FAIL6 '; EXCEPTION WHEN OTHERS THEN res := res||'ok6 '; END;
 -- 7 owner creates invitation (aal2), user claims, reuse refused
 PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated','aal','aal2')::text, true);
 tok := create_founder_invitation('test');
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 r := claim_founder(tok); res := res || CASE WHEN (r->>'founder_number')::int=3 THEN 'ok7 ' ELSE 'FAIL7 ' END;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 BEGIN PERFORM claim_founder(tok); res := res||'FAIL8 '; EXCEPTION WHEN OTHERS THEN res := res||'ok8 '; END;
 -- 9 revoked invitation refused
 PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated','aal','aal2')::text, true);
 tok := create_founder_invitation('rev');
 PERFORM revoke_founder_invitation((SELECT id FROM founder_invitations WHERE note='rev'));
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 BEGIN PERFORM claim_founder(tok); res := res||'FAIL9 '; EXCEPTION WHEN OTHERS THEN res := res||'ok9 '; END;
 -- 10 founder cannot read invitations
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 res := res || CASE WHEN (SELECT count(*) FROM founder_invitations)=0 THEN 'ok10 ' ELSE 'FAIL10 ' END;
 -- 11 own is_verified cannot be changed
 BEGIN UPDATE profiles SET is_verified=true WHERE id=a; res := res||'FAIL11 '; EXCEPTION WHEN insufficient_privilege THEN res := res||'ok11 '; END;
 -- 12 certification intake closed
 BEGIN INSERT INTO certification_requests(adult_confirmed) VALUES (true); res := res||'FAIL12 '; EXCEPTION WHEN OTHERS THEN res := res||'ok12 '; END;
 RESET ROLE;
 RAISE EXCEPTION 'RESULT: %', res;
END $t$;
