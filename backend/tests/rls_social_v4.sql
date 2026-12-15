/* Tests transactionnels Social V4 — tout est annulé par le RAISE final. Utilisateurs @example.test uniquement, jamais l'OWNER. */
DO $t$
DECLARE
 a uuid := gen_random_uuid();
 b uuid := gen_random_uuid();
 c uuid := gen_random_uuid();
 d uuid := gen_random_uuid();
 e uuid := gen_random_uuid();
 res text := '';
 pa uuid;
 pb uuid;
 pc uuid;
 pd uuid;
 collab_post uuid;
 story1 uuid;
 hl uuid;
 chan uuid;
 grp uuid;
 n int;
 tag text;
BEGIN
 INSERT INTO auth.users(id,aud,role,email,email_confirmed_at) VALUES
  (a,'authenticated','authenticated','v4-a@example.test',now()),(b,'authenticated','authenticated','v4-b@example.test',now()),
  (c,'authenticated','authenticated','v4-c@example.test',now()),(d,'authenticated','authenticated','v4-d@example.test',now()),
  (e,'authenticated','authenticated','v4-e@example.test',now());
 -- Post "memory" d'il y a 1 an (même jour), inséré hors rôle authentifié pour dater created_at.
 INSERT INTO public.posts(user_id,kind,caption,visibility,hashtags,created_at) VALUES (a,'photo','memory','public',ARRAY['#oldmem'], now() - interval '1 year');
 SET LOCAL ROLE authenticated;
 -- Profils créés par trigger : on ne fait que les UPDATE username.
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 UPDATE public.profiles SET username='auser' WHERE id=a;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 UPDATE public.profiles SET username='buser' WHERE id=b;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated','aal','aal1')::text, true);
 UPDATE public.profiles SET username='cuser' WHERE id=c;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',d,'role','authenticated','aal','aal1')::text, true);
 UPDATE public.profiles SET username='duser' WHERE id=d;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',e,'role','authenticated','aal','aal1')::text, true);
 UPDATE public.profiles SET username='euser' WHERE id=e;

 -- Suivis mutuels a<->b (amis proches, followers, présence)
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.follows(follower_id,following_id) VALUES (a,b);
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.follows(follower_id,following_id) VALUES (b,a);

 -- 1 Brouillons privés : b ne voit pas le brouillon de a
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.post_drafts(user_id,caption,payload) VALUES (a,'brouillon secret','{}');
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.post_drafts WHERE user_id=a;
 res := res || CASE WHEN n=0 THEN 'ok1 ' ELSE 'FAIL1 ' END;

 -- 2 Collaboration non acceptée invisible sur post privé, visible après acceptation
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.posts(user_id,kind,caption,visibility) VALUES (a,'photo','collab','private') RETURNING id INTO collab_post;
 PERFORM invite_collaborator(collab_post,b);
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.posts WHERE id=collab_post;
 res := res || CASE WHEN n=0 THEN 'ok2a ' ELSE 'FAIL2a ' END;
 PERFORM respond_collaborator(collab_post,true);
 SELECT count(*) INTO n FROM public.posts WHERE id=collab_post;
 res := res || CASE WHEN n=1 THEN 'ok2b ' ELSE 'FAIL2b ' END;
 -- 3 Repost refusé sur post privé (même co-auteur accepté) et sur post d'un bloqueur
 BEGIN INSERT INTO public.reposts(user_id,post_id) VALUES (b,collab_post); res := res||'FAIL3a '; EXCEPTION WHEN OTHERS THEN res := res||'ok3a '; END;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.posts(user_id,kind,caption,visibility) VALUES (c,'photo','post c','public') RETURNING id INTO pc;
 INSERT INTO public.blocks(blocker_id,blocked_id) VALUES (c,b);
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 BEGIN INSERT INTO public.reposts(user_id,post_id) VALUES (b,pc); res := res||'FAIL3b '; EXCEPTION WHEN OTHERS THEN res := res||'ok3b '; END;

 -- 4 Amis proches : story close_friends lue par b (proche), pas par d
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.close_friends(owner_id,friend_id) VALUES (a,b);
 INSERT INTO public.stories(user_id,kind,visibility,media_url) VALUES (a,'photo','close_friends','https://example.test/s.jpg') RETURNING id INTO story1;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.stories WHERE id=story1;
 res := res || CASE WHEN n=1 THEN 'ok4a ' ELSE 'FAIL4a ' END;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',d,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.stories WHERE id=story1;
 res := res || CASE WHEN n=0 THEN 'ok4b ' ELSE 'FAIL4b ' END;

 -- 5 Highlights : créés par a, lisibles par b
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.story_highlights(user_id,title) VALUES (a,'À la une') RETURNING id INTO hl;
 INSERT INTO public.highlight_items(highlight_id,story_id,position) VALUES (hl,story1,0);
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.highlight_items WHERE highlight_id=hl;
 res := res || CASE WHEN n=1 THEN 'ok5 ' ELSE 'FAIL5 ' END;

 -- 6 Notes de profil : visible abonnés mutuels, expirée invisible
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.profile_notes(user_id,body) VALUES (a,'note du jour');
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.profile_notes WHERE user_id=a;
 res := res || CASE WHEN n=1 THEN 'ok6a ' ELSE 'FAIL6a ' END;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 UPDATE public.profile_notes SET expires_at = now() - interval '1 hour' WHERE user_id=a;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.profile_notes WHERE user_id=a;
 res := res || CASE WHEN n=0 THEN 'ok6b ' ELSE 'FAIL6b ' END;

 -- 8 Groupe de discussion + 9 message vocal audio
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 grp := public.create_group_conversation('Groupe V4', ARRAY[b,c]);
 res := res || CASE WHEN grp IS NOT NULL THEN 'ok8 ' ELSE 'FAIL8 ' END;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.messages(conversation_id,sender_id,body,media_kind,media_duration) VALUES (grp,b,'','audio',3.0);
 res := res || 'ok9 ';

 -- 11 Mode invisible : b visible en présence, puis invisible après bascule
 PERFORM presence_ping(true);
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.online_among(ARRAY[b]);
 res := res || CASE WHEN n=1 THEN 'ok11a ' ELSE 'FAIL11a ' END;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 UPDATE public.profiles SET invisible=true WHERE id=b;
 PERFORM presence_ping(true);
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.online_among(ARRAY[b]);
 res := res || CASE WHEN n=0 THEN 'ok11b ' ELSE 'FAIL11b ' END;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 UPDATE public.profiles SET invisible=false WHERE id=b;

 -- 12 Épinglées max 3
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.posts(user_id,kind,caption,visibility) VALUES (a,'photo','p1','public'),(a,'photo','p2','public'),(a,'photo','p3','public'),(a,'photo','p4','public');
 UPDATE public.posts SET pinned_at=now() WHERE user_id=a AND caption IN ('p1','p2','p3');
 BEGIN UPDATE public.posts SET pinned_at=now() WHERE user_id=a AND caption='p4';
   SELECT count(*) INTO n FROM public.posts WHERE user_id=a AND pinned_at IS NOT NULL;
   res := res || CASE WHEN n=3 THEN 'ok12 ' ELSE 'FAIL12 ' END;
 EXCEPTION WHEN OTHERS THEN res := res||'ok12 '; END;

 -- 13 Mentions : @buser notifie b ; @euser (bloqué par a) crée aucune mention
 INSERT INTO public.posts(user_id,kind,caption,visibility) VALUES (a,'photo','Salut @buser et @euser','public') RETURNING id INTO pa;
 SELECT count(*) INTO n FROM public.mentions WHERE post_id=pa AND mentioned_user_id=b;
 res := res || CASE WHEN n=1 THEN 'ok13a ' ELSE 'FAIL13a ' END;
 SELECT count(*) INTO n FROM public.mentions WHERE post_id=pa AND mentioned_user_id=e;
 res := res || CASE WHEN n=0 THEN 'ok13b ' ELSE 'FAIL13b ' END;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.notifications WHERE user_id=b AND kind='mention' AND post_id=pa;
 res := res || CASE WHEN n>=1 THEN 'ok13c ' ELSE 'FAIL13c ' END;

 -- 14 Carrousel : positions 0..9 OK, position 10 refusée
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.post_media(post_id,position,kind,media_url) VALUES (pa,0,'photo','https://example.test/1.jpg'),(pa,1,'photo','https://example.test/2.jpg');
 BEGIN INSERT INTO public.post_media(post_id,position,kind,media_url) VALUES (pa,10,'photo','https://example.test/x.jpg'); res := res||'FAIL14 '; EXCEPTION WHEN OTHERS THEN res := res||'ok14 '; END;

 -- 15 Musique de profil : bibliothèque https OK, son personnel forgé refusé
 UPDATE public.profiles SET profile_music='{"kind":"library","url":"https://example.test/song.mp3"}'::jsonb WHERE id=a;
 res := res || 'ok15a ';
 BEGIN UPDATE public.profiles SET profile_music=jsonb_build_object('kind','own_sound','sound_id',gen_random_uuid()) WHERE id=a; res := res||'FAIL15b '; EXCEPTION WHEN OTHERS THEN res := res||'ok15b '; END;

 -- 7 Chaînes : membre lit, membre non-admin ne publie pas, non-membre ne lit pas
 chan := gen_random_uuid();
 INSERT INTO public.channels(id,owner_id,title) VALUES (chan, a, 'Chaîne V4');
 INSERT INTO public.channel_posts(channel_id,author_id,body) VALUES (chan,a,'Bienvenue');
 INSERT INTO public.channel_members(channel_id,user_id,role) VALUES (chan,b,'member');
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.channel_posts WHERE channel_id=chan;
 res := res || CASE WHEN n=1 THEN 'ok7a ' ELSE 'FAIL7a ' END;
 BEGIN INSERT INTO public.channel_posts(channel_id,author_id,body) VALUES (chan,b,'je publie'); res := res||'FAIL7b '; EXCEPTION WHEN OTHERS THEN res := res||'ok7b '; END;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',d,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.channel_posts WHERE channel_id=chan;
 res := res || CASE WHEN n=0 THEN 'ok7c ' ELSE 'FAIL7c ' END;

 -- 17 Trends : que des interactions réelles (#v4zero sans interaction n'apparaît pas)
 PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.posts(user_id,kind,caption,visibility,hashtags) VALUES (c,'photo','trend','public',ARRAY['#v4trend']) RETURNING id INTO pc;
 INSERT INTO public.posts(user_id,kind,caption,visibility,hashtags) VALUES (c,'photo','zero','public',ARRAY['#v4zero']) RETURNING id INTO pd;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.likes(user_id,post_id) VALUES (d,pc);
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.comments(post_id,user_id,body) VALUES (pc,a,'Super');
 SELECT count(*) INTO n FROM public.trending_hashtags(24) WHERE hashtag='v4trend';
 res := res || CASE WHEN n=1 THEN 'ok17a ' ELSE 'FAIL17a ' END;
 SELECT count(*) INTO n FROM public.trending_hashtags(24) WHERE hashtag='v4zero';
 res := res || CASE WHEN n=0 THEN 'ok17b ' ELSE 'FAIL17b ' END;

 -- 18 Memories : seul le post d'il y a 1 an de a
 SELECT count(*) INTO n FROM public.my_memories() WHERE caption='memory';
 res := res || CASE WHEN n=1 THEN 'ok18 ' ELSE 'FAIL18 ' END;

 -- 19 Préférences de fil privées
 INSERT INTO public.feed_preferences(user_id,mode,muted_hashtags) VALUES (a,'following',ARRAY['spam']);
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.feed_preferences WHERE user_id=a;
 res := res || CASE WHEN n=0 THEN 'ok19 ' ELSE 'FAIL19 ' END;

 -- 20 comments_policy off + followers + filtre de mots
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.posts(user_id,kind,caption,visibility,comments_policy) VALUES (a,'photo','fermé','public','off') RETURNING id INTO pb;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 BEGIN INSERT INTO public.comments(post_id,user_id,body) VALUES (pb,b,'bonjour'); res := res||'FAIL20a '; EXCEPTION WHEN OTHERS THEN res := res||'ok20a '; END;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 UPDATE public.posts SET comments_policy='followers' WHERE id=pb;
 INSERT INTO public.user_comment_filters(user_id,phrase) VALUES (a,'spamword');
 PERFORM set_config('request.jwt.claims', json_build_object('sub',d,'role','authenticated','aal','aal1')::text, true);
 BEGIN INSERT INTO public.comments(post_id,user_id,body) VALUES (pb,d,'salut'); res := res||'FAIL20b '; EXCEPTION WHEN OTHERS THEN res := res||'ok20b '; END;
 PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.comments(post_id,user_id,body) VALUES (pb,b,'commentaire légitime');
 res := res || 'ok20c ';
 BEGIN INSERT INTO public.comments(post_id,user_id,body) VALUES (pb,b,'un spamword ici'); res := res||'FAIL20d '; EXCEPTION WHEN OTHERS THEN res := res||'ok20d '; END;

 -- Blocage respecté sur une chaîne : a bloque c (membre), c ne lit plus la chaîne
 PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated','aal','aal1')::text, true);
 INSERT INTO public.channel_members(channel_id,user_id,role) VALUES (chan,c,'member');
 INSERT INTO public.blocks(blocker_id,blocked_id) VALUES (a,c);
 PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated','aal','aal1')::text, true);
 SELECT count(*) INTO n FROM public.channel_posts WHERE channel_id=chan;
 res := res || CASE WHEN n=0 THEN 'ok7d ' ELSE 'FAIL7d ' END;

 RESET ROLE;
 RAISE EXCEPTION 'RESULT: %', res;
END $t$;
