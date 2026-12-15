/* Transactional tests (rolled back by the final RAISE). OWNER uuid is the real one;
   no row is inserted into auth.users. */
DO $t$
DECLARE owner uuid := 'efc1b1a7-6cd7-476f-b095-d97fac0a4dfd';
        stranger uuid := '11111111-2222-3333-4444-555555555555';
        res text := ''; n integer;
BEGIN
 SET LOCAL ROLE authenticated;
 -- 1 non-owner cannot call the RPC (even aal2)
 PERFORM set_config('request.jwt.claims', json_build_object('sub',stranger,'role','authenticated','aal','aal2')::text, true);
 BEGIN PERFORM set_seasonal_theme('test_seasonal', now(), now()+interval '1 day', true); res := res||'FAIL1 '; EXCEPTION WHEN OTHERS THEN res := res||'ok1 '; END;
 -- 2 owner without aal2 refused
 PERFORM set_config('request.jwt.claims', json_build_object('sub',owner,'role','authenticated','aal','aal1')::text, true);
 BEGIN PERFORM set_seasonal_theme('test_seasonal', now(), now()+interval '1 day', true); res := res||'FAIL2 '; EXCEPTION WHEN OTHERS THEN res := res||'ok2 '; END;
 -- 3 owner aal2 can upsert
 PERFORM set_config('request.jwt.claims', json_build_object('sub',owner,'role','authenticated','aal','aal2')::text, true);
 BEGIN
   PERFORM set_seasonal_theme('test_seasonal', '2026-12-01 00:00 Europe/Paris'::timestamptz, '2026-12-26 23:59:59 Europe/Paris'::timestamptz, true);
   res := res || CASE WHEN EXISTS(SELECT 1 FROM seasonal_themes WHERE key='test_seasonal' AND enabled) THEN 'ok3 ' ELSE 'FAIL3 ' END;
 EXCEPTION WHEN OTHERS THEN res := res||'FAIL3 '; END;
 -- 4 direct write refused for owner-as-client
 BEGIN INSERT INTO seasonal_themes(key,title,starts_at,ends_at,enabled) VALUES ('direct_write','x',now(),now()+interval '1 day',true); res := res||'FAIL4 '; EXCEPTION WHEN OTHERS THEN res := res||'ok4 '; END;
 BEGIN UPDATE seasonal_themes SET enabled=false WHERE key='christmas_2026'; res := res||'FAIL5 '; EXCEPTION WHEN OTHERS THEN res := res||'ok5 '; END;
 -- 6 invalid window refused even for owner
 BEGIN PERFORM set_seasonal_theme('test_seasonal', now(), now()-interval '1 day', true); res := res||'FAIL6 '; EXCEPTION WHEN OTHERS THEN res := res||'ok6 '; END;
 -- 7 stranger (authenticated) reads enabled rows only
 PERFORM set_config('request.jwt.claims', json_build_object('sub',stranger,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM seasonal_themes WHERE key IN ('christmas_2026','newyear_2027');
 res := res || CASE WHEN n=2 THEN 'ok7 ' ELSE 'FAIL7 ' END;
 SELECT count(*) INTO n FROM seasonal_themes WHERE key='novameet_anniversary';
 res := res || CASE WHEN n=0 THEN 'ok8 ' ELSE 'FAIL8 ' END;
 -- 9 anon reads enabled rows
 SET LOCAL ROLE anon;
 PERFORM set_config('request.jwt.claims', json_build_object('role','anon')::text, true);
 SELECT count(*) INTO n FROM seasonal_themes WHERE key='christmas_2026';
 res := res || CASE WHEN n=1 THEN 'ok9 ' ELSE 'FAIL9 ' END;
 SELECT count(*) INTO n FROM seasonal_themes WHERE key='novameet_anniversary';
 res := res || CASE WHEN n=0 THEN 'ok10 ' ELSE 'FAIL10 ' END;
 RESET ROLE;
 RAISE EXCEPTION 'RESULT: %', res;
END $t$;
