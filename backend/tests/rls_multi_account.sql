-- NovaMeet RLS / storage / privilege test with simulated accounts.
-- Runs entirely inside a transaction that is ROLLED BACK: nothing is kept in the database.
-- Run: backend/scripts/sql.sh backend/tests/rls_multi_account.sql
-- A = author, B = becomes A's friend (mutual follow), C = blocked by A, D = stranger.
begin;

create temp table t_results (n serial, name text, expected text, got text) on commit drop;
grant all on t_results to public;
grant usage, select on sequence t_results_n_seq to public;

create temp table t_ids (k text, v uuid) on commit drop;
grant all on t_ids to public;

create function pg_temp.t_try(q text) returns text language plpgsql as $$
declare r text;
begin
  execute q into r;
  return coalesce(r, 'null');
exception when others then
  return 'ERR ' || sqlstate;
end $$;

create function pg_temp.t_as(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;

create function pg_temp.t_check(name text, expected text, q text) returns void language plpgsql as $$
begin
  insert into t_results (name, expected, got) values (name, expected, pg_temp.t_try(q));
end $$;

insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, created_at, updated_at)
values
 ('00000000-0000-4000-a000-00000000000a', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'qa-a@novameet.test', '{"username":"qa_alice","first_name":"Alice","birth_date":"1995-04-02","country":"FR","city":"Lyon","language":"fr"}', now(), now()),
 ('00000000-0000-4000-a000-00000000000b', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'qa-b@novameet.test', '{"username":"qa_bruno","first_name":"Bruno"}', now(), now()),
 ('00000000-0000-4000-a000-00000000000c', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'qa-c@novameet.test', '{"username":"qa_chloe"}', now(), now()),
 ('00000000-0000-4000-a000-00000000000d', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'qa-d@novameet.test', '{"username":"qa_dina"}', now(), now());

-- signup trigger
select pg_temp.t_check('signup trigger creates profile + private profile', '4', $q$select (select count(*) from profiles where username like 'qa\_%') + (select count(*) from private_profiles where id::text like '00000000-0000-4000-a000-00000000000%') - 4 || ''$q$);
select pg_temp.t_check('signup keeps country/city/language', 'FR Lyon fr', $q$select country||' '||city||' '||language from profiles where username='qa_alice'$q$);

-- ===== A publishes
select pg_temp.t_as('00000000-0000-4000-a000-00000000000a');
select pg_temp.t_check('A inserts public post', 'OK', $q$insert into posts (user_id, kind, caption) values ('00000000-0000-4000-a000-00000000000a','text','Bonjour public') returning 'OK'$q$);
select pg_temp.t_check('A inserts friends post with private media', 'OK', $q$insert into posts (user_id, kind, caption, media_path, media_bucket, visibility) values ('00000000-0000-4000-a000-00000000000a','photo','Pour les amis','00000000-0000-4000-a000-00000000000a/p2.jpg','private-media','friends') returning 'OK'$q$);
select pg_temp.t_check('A cannot reference a file outside own folder', 'ERR 42501', $q$insert into posts (user_id, kind, caption, media_path, media_bucket) values ('00000000-0000-4000-a000-00000000000a','photo','x','00000000-0000-4000-a000-00000000000b/z.jpg','private-media') returning 'OK'$q$);
select pg_temp.t_check('A cannot post as B', 'ERR 42501', $q$insert into posts (user_id, kind, caption) values ('00000000-0000-4000-a000-00000000000b','text','usurpation') returning 'OK'$q$);
select pg_temp.t_check('A cannot fake like_count', 'ERR 42501', $q$insert into posts (user_id, kind, caption, like_count) values ('00000000-0000-4000-a000-00000000000a','text','x', 999) returning 'OK'$q$);
select pg_temp.t_check('A uploads private file in own folder', 'OK', $q$insert into storage.objects (bucket_id, name, owner_id) values ('private-media','00000000-0000-4000-a000-00000000000a/p2.jpg','00000000-0000-4000-a000-00000000000a') returning 'OK'$q$);
select pg_temp.t_check('A cannot upload into B folder', 'ERR 42501', $q$insert into storage.objects (bucket_id, name) values ('private-media','00000000-0000-4000-a000-00000000000b/evil.jpg') returning 'OK'$q$);
select pg_temp.t_check('A inserts friends story', 'OK', $q$insert into stories (user_id, kind, media_path, media_bucket, visibility) values ('00000000-0000-4000-a000-00000000000a','photo','00000000-0000-4000-a000-00000000000a/p2.jpg','private-media','friends') returning 'OK'$q$);
select pg_temp.t_check('A cannot self-verify', 'ERR 42501', $q$update profiles set is_verified = true where id = auth.uid() returning 'OK'$q$);
select pg_temp.t_check('A cannot change country after signup', 'ERR 42501', $q$update profiles set country = 'US' where id = auth.uid() returning 'OK'$q$);
select pg_temp.t_check('A edits bio', 'OK', $q$update profiles set bio = 'Salut' where id = auth.uid() returning 'OK'$q$);
select pg_temp.t_check('A blocks C', 'OK', $q$insert into blocks (blocker_id, blocked_id) values ('00000000-0000-4000-a000-00000000000a','00000000-0000-4000-a000-00000000000c') returning 'OK'$q$);
reset role;

-- ===== B, stranger at first
select pg_temp.t_as('00000000-0000-4000-a000-00000000000b');
select pg_temp.t_check('B sees A public post', '1', $q$select count(*)::text from posts where user_id='00000000-0000-4000-a000-00000000000a' and visibility='public'$q$);
select pg_temp.t_check('B (stranger) cannot see friends post', '0', $q$select count(*)::text from posts where id=(select id from posts where caption='Pour les amis')$q$);
select pg_temp.t_check('B (stranger) cannot sign private file', '0', $q$select count(*)::text from storage.objects where name='00000000-0000-4000-a000-00000000000a/p2.jpg'$q$);
select pg_temp.t_check('B follows A', 'OK', $q$insert into follows (follower_id, following_id) values ('00000000-0000-4000-a000-00000000000b','00000000-0000-4000-a000-00000000000a') returning 'OK'$q$);
select pg_temp.t_check('B one-way follower still cannot see friends post', '0', $q$select count(*)::text from posts where id=(select id from posts where caption='Pour les amis')$q$);
select pg_temp.t_check('B cannot read A notifications', '0', $q$select count(*)::text from notifications where user_id='00000000-0000-4000-a000-00000000000a'$q$);
select pg_temp.t_check('B cannot read A private profile (birth date)', '0', $q$select count(*)::text from private_profiles where id='00000000-0000-4000-a000-00000000000a'$q$);
select pg_temp.t_check('B cannot comment friends post', 'ERR 42501', $q$insert into comments (post_id, user_id, body) values ((select id from posts where caption='Pour les amis'),'00000000-0000-4000-a000-00000000000b','hey') returning 'OK'$q$);
select pg_temp.t_check('B likes public post', 'OK', $q$insert into likes (user_id, post_id) values ('00000000-0000-4000-a000-00000000000b',(select id from posts where caption='Bonjour public')) returning 'OK'$q$);
select pg_temp.t_check('B comments public post', 'OK', $q$insert into comments (post_id, user_id, body) values ((select id from posts where caption='Bonjour public'),'00000000-0000-4000-a000-00000000000b','Super !') returning 'OK'$q$);
select pg_temp.t_check('B reports A post', 'OK', $q$insert into reports (reporter_id, target_user_id, target_post_id, reason) values ('00000000-0000-4000-a000-00000000000b','00000000-0000-4000-a000-00000000000a',(select id from posts where caption='Bonjour public'),'spam') returning 'OK'$q$);
select pg_temp.t_check('B cannot report himself', 'ERR 42501', $q$insert into reports (reporter_id, target_user_id, reason) values ('00000000-0000-4000-a000-00000000000b','00000000-0000-4000-a000-00000000000b','spam') returning 'OK'$q$);
select pg_temp.t_check('B cannot see A block list', '0', $q$select count(*)::text from blocks where blocker_id='00000000-0000-4000-a000-00000000000a'$q$);
reset role;

-- ===== A follows back -> friends
select pg_temp.t_as('00000000-0000-4000-a000-00000000000a');
select pg_temp.t_check('A got follow + like + comment notifications', '3', $q$select count(*)::text from notifications where user_id=auth.uid()$q$);
select pg_temp.t_check('A follows B back', 'OK', $q$insert into follows (follower_id, following_id) values ('00000000-0000-4000-a000-00000000000a','00000000-0000-4000-a000-00000000000b') returning 'OK'$q$);
select pg_temp.t_check('A opens DM with B', 'OK', $q$select case when get_or_create_direct_conversation('00000000-0000-4000-a000-00000000000b') is not null then 'OK' end$q$);
select pg_temp.t_check('A sends message', 'OK', $q$insert into messages (conversation_id, sender_id, body) select conversation_id, auth.uid(), 'Salut Bruno' from conversation_members where user_id = auth.uid() limit 1 returning 'OK'$q$);
select pg_temp.t_check('A uploads DM photo in conversation folder', 'OK', $q$insert into storage.objects (bucket_id, name) select 'private-media', '00000000-0000-4000-a000-00000000000a/dm/' || conversation_id || '/m1.jpg' from conversation_members where user_id = auth.uid() limit 1 returning 'OK'$q$);
reset role;
insert into t_ids select 'conv', conversation_id from conversation_members where user_id='00000000-0000-4000-a000-00000000000a' limit 1;

select pg_temp.t_as('00000000-0000-4000-a000-00000000000b');
select pg_temp.t_check('B (friend) sees friends post', '1', $q$select count(*)::text from posts where id=(select id from posts where caption='Pour les amis')$q$);
select pg_temp.t_check('B (friend) sees friends story', '1', $q$select count(*)::text from stories where user_id='00000000-0000-4000-a000-00000000000a'$q$);
select pg_temp.t_check('B (friend) can sign private file', '1', $q$select count(*)::text from storage.objects where name='00000000-0000-4000-a000-00000000000a/p2.jpg'$q$);
select pg_temp.t_check('B reads A message', '1', $q$select count(*)::text from messages$q$);
select pg_temp.t_check('B can sign DM photo', '1', $q$select count(*)::text from storage.objects where name like '00000000-0000-4000-a000-00000000000a/dm/%'$q$);
select pg_temp.t_check('B got message notification', '1', $q$select count(*)::text from notifications where kind='message' and user_id=auth.uid()$q$);
select pg_temp.t_check('B marks conversation read', 'OK', $q$update conversation_members set last_read_at = now() where user_id = auth.uid() returning 'OK'$q$);
select pg_temp.t_check('B cannot move membership to another conversation', 'ERR 42501', $q$update conversation_members set conversation_id = gen_random_uuid() where user_id = auth.uid() returning 'OK'$q$);
reset role;

-- ===== D, stranger
select pg_temp.t_as('00000000-0000-4000-a000-00000000000d');
select pg_temp.t_check('D cannot read A/B messages', '0', $q$select count(*)::text from messages$q$);
select pg_temp.t_check('D cannot read A/B conversation', '0', $q$select count(*)::text from conversations$q$);
select pg_temp.t_check('D cannot sign DM photo', '0', $q$select count(*)::text from storage.objects where name like '00000000-0000-4000-a000-00000000000a/dm/%'$q$);
select pg_temp.t_check('D cannot sign friends file', '0', $q$select count(*)::text from storage.objects where bucket_id='private-media'$q$);
select pg_temp.t_check('D cannot see friends story', '0', $q$select count(*)::text from stories$q$);
select pg_temp.t_check('D cannot insert message into A/B conversation', 'ERR 42501', $q$insert into messages (conversation_id, sender_id, body) select (select v from t_ids where k='conv'), auth.uid(), 'intrus' returning 'OK'$q$);
select pg_temp.t_check('D finds A by city search', '1', $q$select count(*)::text from profiles where city ilike '%lyon%'$q$);
reset role;

-- ===== C, blocked by A
select pg_temp.t_as('00000000-0000-4000-a000-00000000000c');
select pg_temp.t_check('C (blocked) cannot see A public post', '0', $q$select count(*)::text from posts where user_id='00000000-0000-4000-a000-00000000000a'$q$);
select pg_temp.t_check('C (blocked) cannot follow A', 'ERR 42501', $q$insert into follows (follower_id, following_id) values ('00000000-0000-4000-a000-00000000000c','00000000-0000-4000-a000-00000000000a') returning 'OK'$q$);
select pg_temp.t_check('C (blocked) cannot open DM with A', 'ERR P0001', $q$select get_or_create_direct_conversation('00000000-0000-4000-a000-00000000000a')::text$q$);
reset role;

-- ===== A goes private: public posts become friends-only
select pg_temp.t_as('00000000-0000-4000-a000-00000000000a');
select pg_temp.t_check('A switches to private account', 'OK', $q$update profiles set is_private = true where id = auth.uid() returning 'OK'$q$);
reset role;
select pg_temp.t_as('00000000-0000-4000-a000-00000000000d');
select pg_temp.t_check('D cannot see posts of private account', '0', $q$select count(*)::text from posts where user_id='00000000-0000-4000-a000-00000000000a'$q$);
reset role;
select pg_temp.t_as('00000000-0000-4000-a000-00000000000b');
select pg_temp.t_check('B (friend) still sees private account posts', '2', $q$select count(*)::text from posts where user_id='00000000-0000-4000-a000-00000000000a'$q$);
reset role;

-- ===== anonymous (public key, not signed in)
set local role anon;
select pg_temp.t_check('anon cannot read profiles', 'ERR 42501', $q$select count(*)::text from profiles$q$);
select pg_temp.t_check('anon cannot read posts', 'ERR 42501', $q$select count(*)::text from posts$q$);
reset role;

select n, case when got = expected then 'PASS' else 'FAIL' end status, name, expected, got from t_results order by n;
rollback;
