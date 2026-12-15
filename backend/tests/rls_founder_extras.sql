/* Transactional tests (everything rolled back by the final RAISE). No persistent account is created. */
DO $t$
DECLARE o uuid := 'efc1b1a7-6cd7-476f-b095-d97fac0a4dfd'; a uuid := gen_random_uuid(); b uuid := gen_random_uuid();
 res text := ''; tok text; r jsonb; n integer;
BEGIN
 INSERT INTO auth.users(id,aud,role,email,email_confirmed_at) VALUES
  (a,'authenticated','authenticated','qa-a@example.test',now()),
  (b,'authenticated','authenticated','qa-b@example.test',now());
 -- profiles are created by trigger; touch them like the real client would
 UPDATE profiles SET bio = 'qa' WHERE id = a;
 SET LOCAL ROLE authenticated;
 -- owner (aal2) then founder a claims via invitation
 PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated','aal','aal2')::text, true);
 r := claim_owner();
 tok := create_founder_invitation('test24');
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 r := claim_founder(tok);
 -- 1 founder numbered 003
 res := res || CASE WHEN (r->>'founder_number')::int = 3 THEN 'ok1 ' ELSE 'FAIL1 ' END;
 -- 2 exactly one founder_welcome notification for a, none for b/o
 SELECT count(*) INTO n FROM notifications WHERE user_id = a AND kind = 'founder_welcome';
 res := res || CASE WHEN n = 1 THEN 'ok2 ' ELSE 'FAIL2 ' END;
 SELECT count(*) INTO n FROM notifications WHERE user_id IN (b, o) AND kind = 'founder_welcome';
 res := res || CASE WHEN n = 0 THEN 'ok3 ' ELSE 'FAIL3 ' END;
 -- 4 body is the exact welcome sentence
 SELECT count(*) INTO n FROM notifications WHERE user_id = a AND kind = 'founder_welcome'
   AND body = 'Votre invitation exclusive est arrivée ! Vous faites désormais partie des 100 membres fondateurs de NovaMeet. Une nouvelle aventure commence.';
 res := res || CASE WHEN n = 1 THEN 'ok4 ' ELSE 'FAIL4 ' END;
 -- 5 founders_count is the real total (owner + a) callers see it
 res := res || CASE WHEN founders_count() = 2 THEN 'ok5 ' ELSE 'FAIL5 ' END;
 -- 6 client cannot insert a role / notification directly
 BEGIN INSERT INTO app_roles(user_id,role,founder_number) VALUES (b,'founder',4); res := res||'FAIL6 '; EXCEPTION WHEN OTHERS THEN res := res||'ok6 '; END;
 BEGIN INSERT INTO notifications(user_id,kind,body) VALUES (a,'founder_welcome','x'); res := res||'FAIL7 '; EXCEPTION WHEN OTHERS THEN res := res||'ok7 '; END;
 -- 8 a sees only his own welcome notification
 SELECT count(*) INTO n FROM notifications WHERE kind = 'founder_welcome';
 res := res || CASE WHEN n = 1 THEN 'ok8 ' ELSE 'FAIL8 ' END;
 RESET ROLE;
 RAISE EXCEPTION 'RESULT: %', res;
END $t$;
