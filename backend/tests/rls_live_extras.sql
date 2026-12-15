/* Transactional tests for 29_live_extras (rolled back by the final RAISE). No persistent account.
   Profiles are created by the auth.users trigger; UUIDs below are fresh test accounts only. */
DO $t$
DECLARE h uuid := gen_random_uuid(); v uuid := gen_random_uuid(); c uuid := gen_random_uuid();
        f uuid := gen_random_uuid(); w uuid := gen_random_uuid(); lv uuid; n int;
 res text := '';
BEGIN
 INSERT INTO auth.users(id,aud,role,email,email_confirmed_at) VALUES
  (h,'authenticated','authenticated','live29-h@example.test',now()),
  (v,'authenticated','authenticated','live29-v@example.test',now()),
  (c,'authenticated','authenticated','live29-c@example.test',now()),
  (f,'authenticated','authenticated','live29-f@example.test',now()),
  (w,'authenticated','authenticated','live29-w@example.test',now());
 INSERT INTO public.feature_flags(key,enabled,note) VALUES ('live',true,'test')
   ON CONFLICT (key) DO UPDATE SET enabled = true;
 -- f follows h (will be notified), w follows h but turned live notifications off
 UPDATE public.private_profiles SET notify_live = false WHERE id = w;
 SET LOCAL ROLE authenticated;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',f,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.follows(follower_id, following_id) VALUES (f,h);
 PERFORM set_config('request.jwt.claims', json_build_object('sub',w,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.follows(follower_id, following_id) VALUES (w,h);
 RESET ROLE;
 -- 1 host starts a collective live inviting c
 PERFORM set_config('request.jwt.claims', json_build_object('sub',h,'role','authenticated','aal','aal1')::text, true);
 SET LOCAL ROLE authenticated;
 lv := (start_live('Live extras','collective',ARRAY[c])).id;
 RESET ROLE;
 SELECT count(*) INTO n FROM public.notifications WHERE user_id=f AND kind='live' AND actor_id=h;
 res := res || CASE WHEN n=1 THEN 'ok1 ' ELSE 'FAIL1 ' END;
 -- 2 w opted out of live notifications: none
 SELECT count(*) INTO n FROM public.notifications WHERE user_id=w AND kind='live' AND actor_id=h;
 res := res || CASE WHEN n=0 THEN 'ok2 ' ELSE 'FAIL2 ' END;
 -- 3 c received the cohost invitation notification
 SELECT count(*) INTO n FROM public.notifications WHERE user_id=c AND kind='live_cohost' AND actor_id=h;
 res := res || CASE WHEN n=1 THEN 'ok3 ' ELSE 'FAIL3 ' END;
 -- 4 c accepts directly (invited -> joined) — was impossible with the 22 guard
 PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated','aal','aal1')::text, true);
 UPDATE public.live_participants SET status='joined' WHERE live_id=lv AND user_id=c;
 SELECT count(*) INTO n FROM public.live_participants WHERE live_id=lv AND user_id=c AND status='joined';
 res := res || CASE WHEN n=1 THEN 'ok4 ' ELSE 'FAIL4 ' END;
 -- 5 c cannot decline someone else / cannot touch comments_muted on self
 BEGIN UPDATE public.live_participants SET comments_muted=true WHERE live_id=lv AND user_id=c; res:=res||'FAIL5 ';
 EXCEPTION WHEN OTHERS THEN res:=res||'ok5 '; END;
 -- 6 viewer joins and posts a Christmas reaction
 PERFORM set_config('request.jwt.claims', json_build_object('sub',v,'role','authenticated','aal','aal1')::text, true);
 PERFORM join_live(lv);
 INSERT INTO public.live_reactions(live_id,user_id,emoji) VALUES (lv,v,'🎄');
 res := res||'ok6 ';
 -- 7 an emoji outside the allowed list is still refused
 BEGIN INSERT INTO public.live_reactions(live_id,user_id,emoji) VALUES (lv,v,'🦄'); res:=res||'FAIL7 ';
 EXCEPTION WHEN OTHERS THEN res:=res||'ok7 '; END;
 -- 8 a declined cohost cannot re-enter through join_live
 RESET ROLE;
 PERFORM set_config('request.jwt.claims', '{}', true);
 UPDATE public.live_participants SET status='declined' WHERE live_id=lv AND user_id=c;
 SET LOCAL ROLE authenticated;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated','aal','aal1')::text, true);
 BEGIN PERFORM join_live(lv); res:=res||'FAIL8 ';
 EXCEPTION WHEN OTHERS THEN res:=res||'ok8 '; END;
 RESET ROLE;
 RAISE EXCEPTION 'RESULT: %', res;
END $t$;
