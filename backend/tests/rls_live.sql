/* Transactional tests (everything rolled back by the final RAISE). No persistent account is created. */
DO $t$
DECLARE h uuid := gen_random_uuid(); v uuid := gen_random_uuid(); w uuid := gen_random_uuid();
 res text := ''; lv uuid; st text;
BEGIN
 INSERT INTO auth.users(id,aud,role,email,email_confirmed_at) VALUES
  (h,'authenticated','authenticated','live-h@example.test',now()),
  (v,'authenticated','authenticated','live-v@example.test',now()),
  (w,'authenticated','authenticated','live-w@example.test',now());
 INSERT INTO public.feature_flags(key,enabled,note) VALUES ('live',true,'test')
   ON CONFLICT (key) DO UPDATE SET enabled = true;
 SET LOCAL ROLE authenticated;
 -- 1 host starts a live and joins as host
 PERFORM set_config('request.jwt.claims', json_build_object('sub',h,'role','authenticated','aal','aal1')::text, true);
 lv := (start_live('Test live','individual','{}')).id; res := res||'ok1 ';
 -- 2 viewer joins and comments
 PERFORM set_config('request.jwt.claims', json_build_object('sub',v,'role','authenticated','aal','aal1')::text, true);
 PERFORM join_live(lv);
 INSERT INTO live_comments(live_id,user_id,body) VALUES (lv,v,'Bonjour');
 res := res||'ok2 ';
 -- 3 viewer cannot end the live
 BEGIN PERFORM end_live(lv); res := res||'FAIL3 '; EXCEPTION WHEN OTHERS THEN res := res||'ok3 '; END;
 -- 4 viewer cannot ban someone directly
 BEGIN INSERT INTO live_bans(live_id,user_id,banned_by) VALUES (lv,w,v); res := res||'FAIL4 '; EXCEPTION WHEN OTHERS THEN res := res||'ok4 '; END;
 -- 5 viewer cannot moderate via RPC
 BEGIN PERFORM moderate_live(lv,w,'ban'); res := res||'FAIL5 '; EXCEPTION WHEN OTHERS THEN res := res||'ok5 '; END;
 -- 6 viewer cannot toggle comments on the live row (RLS: 0 rows, status unchanged)
 UPDATE lives SET comments_enabled=false WHERE id=lv;
 SELECT status||'/'||comments_enabled INTO st FROM lives WHERE id=lv;
 res := res || CASE WHEN st='live/true' THEN 'ok6 ' ELSE 'FAIL6 ' END;
 -- 7 host mutes the viewer's comments: comment insert refused
 PERFORM set_config('request.jwt.claims', json_build_object('sub',h,'role','authenticated','aal','aal1')::text, true);
 PERFORM moderate_live(lv,v,'mute_comments');
 PERFORM set_config('request.jwt.claims', json_build_object('sub',v,'role','authenticated','aal','aal1')::text, true);
 BEGIN INSERT INTO live_comments(live_id,user_id,body) VALUES (lv,v,'spam'); res := res||'FAIL7 '; EXCEPTION WHEN OTHERS THEN res := res||'ok7 '; END;
 -- 8 host bans the viewer: they can no longer comment or rejoin
 PERFORM set_config('request.jwt.claims', json_build_object('sub',h,'role','authenticated','aal','aal1')::text, true);
 PERFORM moderate_live(lv,v,'ban');
 PERFORM set_config('request.jwt.claims', json_build_object('sub',v,'role','authenticated','aal','aal1')::text, true);
 BEGIN INSERT INTO live_comments(live_id,user_id,body) VALUES (lv,v,'encore'); res := res||'FAIL8 '; EXCEPTION WHEN OTHERS THEN res := res||'ok8 '; END;
 BEGIN PERFORM join_live(lv); res := res||'FAIL9 '; EXCEPTION WHEN OTHERS THEN res := res||'ok9 '; END;
 -- 10 viewer cannot change own role to cohost
 BEGIN UPDATE live_participants SET role='cohost' WHERE live_id=lv AND user_id=v; res := res||'FAIL10 '; EXCEPTION WHEN OTHERS THEN res := res||'ok10 '; END;
 -- 11 host ends the live
 PERFORM set_config('request.jwt.claims', json_build_object('sub',h,'role','authenticated','aal','aal1')::text, true);
 PERFORM end_live(lv);
 SELECT status INTO st FROM lives WHERE id=lv;
 res := res || CASE WHEN st='ended' THEN 'ok11 ' ELSE 'FAIL11 ' END;
 RESET ROLE;
 RAISE EXCEPTION 'RESULT: %', res;
END $t$;
