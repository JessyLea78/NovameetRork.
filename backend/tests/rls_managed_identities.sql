/* Transactional tests for editorial identities (migration 17/18). Everything is rolled back by the final RAISE.
   Uses the real OWNER row and a temporary stranger account created inside the transaction. */
DO $t$
DECLARE o uuid; s uuid := gen_random_uuid(); f uuid; res text := ''; n int; r jsonb;
BEGIN
 SELECT user_id INTO o FROM app_roles WHERE role='owner';
 SELECT id INTO f FROM profiles WHERE username='nova.funny';
 INSERT INTO auth.users(id,aud,role,email,email_confirmed_at) VALUES (s,'authenticated','authenticated','qa-stranger@example.test',now());
 SET LOCAL ROLE authenticated;
 -- 1 OWNER without TOTP (aal1) cannot act as an editorial profile
 PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated','aal','aal1')::text, true);
 PERFORM set_config('request.headers', json_build_object('x-nova-acting-as',f)::text, true);
 BEGIN INSERT INTO posts(user_id,kind,caption) VALUES (f,'text','t1'); res:=res||'FAIL1 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok1 '; END;
 -- 2 stranger in aal2 cannot act as an editorial profile
 PERFORM set_config('request.jwt.claims', json_build_object('sub',s,'role','authenticated','aal','aal2')::text, true);
 BEGIN INSERT INTO posts(user_id,kind,caption) VALUES (f,'text','t2'); res:=res||'FAIL2 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok2 '; END;
 -- 3 stranger without header cannot post as the editorial profile
 PERFORM set_config('request.headers', '{}', true);
 BEGIN INSERT INTO posts(user_id,kind,caption) VALUES (f,'text','t3'); res:=res||'FAIL3 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok3 '; END;
 -- 4 OWNER aal2 cannot act as a profile he does not manage (the stranger)
 PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated','aal','aal2')::text, true);
 PERFORM set_config('request.headers', json_build_object('x-nova-acting-as',s)::text, true);
 BEGIN INSERT INTO posts(user_id,kind,caption) VALUES (s,'text','t4'); res:=res||'FAIL4 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok4 '; END;
 -- 5 OWNER aal2 acting as nova.funny can publish
 PERFORM set_config('request.headers', json_build_object('x-nova-acting-as',f)::text, true);
 BEGIN INSERT INTO posts(user_id,kind,caption) VALUES (f,'text','t5'); res:=res||'ok5 '; EXCEPTION WHEN OTHERS THEN res:=res||'FAIL5('||SQLERRM||') '; END;
 -- 6 stranger cannot read editorial stats
 PERFORM set_config('request.headers', '{}', true);
 PERFORM set_config('request.jwt.claims', json_build_object('sub',s,'role','authenticated','aal','aal2')::text, true);
 BEGIN PERFORM profile_stats(f,30); res:=res||'FAIL6 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok6 '; END;
 -- 7 stranger cannot edit an editorial profile
 UPDATE profiles SET bio='hack' WHERE id=f; GET DIAGNOSTICS n = ROW_COUNT;
 res := res || CASE WHEN n=0 THEN 'ok7 ' ELSE 'FAIL7 ' END;
 -- 8 stranger cannot create an editorial profile
 BEGIN PERFORM create_editorial_profile('nova.fake','x','x'); res:=res||'FAIL8 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok8 '; END;
 -- 9 stranger sees only himself in my_identities
 res := res || CASE WHEN (SELECT count(*) FROM my_identities())<=1 THEN 'ok9 ' ELSE 'FAIL9 ' END;
 -- 10 OWNER sees 13 identities and reads cumulated stats
 PERFORM set_config('request.jwt.claims', json_build_object('sub',o,'role','authenticated','aal','aal2')::text, true);
 n := (SELECT count(*) FROM my_identities());
 r := profile_stats(f,7);
 res := res || CASE WHEN n=13 AND r ? 'post_views' THEN 'ok10 ' ELSE 'FAIL10('||n||') ' END;
 -- 11 a malformed header is refused, not ignored
 PERFORM set_config('request.headers', '{"x-nova-acting-as":"not-a-uuid"}', true);
 BEGIN PERFORM acting_uid(); res:=res||'FAIL11 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok11 '; END;
 -- 12 stranger cannot grant himself a role
 PERFORM set_config('request.headers', '{}', true);
 PERFORM set_config('request.jwt.claims', json_build_object('sub',s,'role','authenticated','aal','aal2')::text, true);
 BEGIN INSERT INTO app_roles(user_id,role,founder_number) VALUES (s,'founder',50); res:=res||'FAIL12 '; EXCEPTION WHEN OTHERS THEN res:=res||'ok12 '; END;
 RESET ROLE;
 RAISE EXCEPTION 'RESULT: %', res;
END $t$;
