-- 18 — Link the OWNER account and seed the 12 official editorial identities (additive, reversible).
-- OWNER = novameet.contact@gmail.com (e-mail confirmed 2026-12-15). Every admin action and every use of an
-- editorial identity still requires an aal2 (TOTP) session through assert_owner()/acting_uid().
DO $$
DECLARE
  owner_id uuid;
  base text := 'https://konpsvqdyqrbmcfefabu.supabase.co/storage/v1/object/public/media/official/';
  r record;
  nid uuid;
BEGIN
  SELECT id INTO owner_id FROM auth.users
   WHERE email = 'novameet.contact@gmail.com' AND email_confirmed_at IS NOT NULL;
  IF owner_id IS NULL THEN RAISE EXCEPTION 'owner_account_missing_or_unconfirmed'; END IF;

  -- Only one OWNER may ever exist.
  IF EXISTS (SELECT 1 FROM app_roles WHERE role = 'owner' AND user_id <> owner_id) THEN
    RAISE EXCEPTION 'another_owner_exists'; END IF;
  INSERT INTO app_roles(user_id, role, founder_number) VALUES (owner_id, 'owner', 1)
    ON CONFLICT (user_id) DO UPDATE SET role = 'owner', founder_number = 1;

  -- Official platform profiles are verified by the platform itself (not a user-requested certification).
  PERFORM set_config('request.jwt.claim.role', 'service_role', true);
  PERFORM set_config('request.jwt.claims', '{"role":"service_role"}', true);

  UPDATE profiles SET username = 'novameet', display_name = 'NovaMeet Support / Contact',
    bio = 'Compte officiel NovaMeet — support, contact et annonces. MEET BEYOND BORDERS 🌍',
    avatar_url = base || 'novameet.jpg', is_verified = true, updated_at = now()
  WHERE id = owner_id;

  FOR r IN SELECT * FROM (VALUES
    ('novameet.official','NovaMeet Official','Les nouveautés, annonces et coulisses de NovaMeet. MEET BEYOND BORDERS.'),
    ('nova.funny','Nova Funny','Blagues, mèmes et fous rires du monde entier 😂'),
    ('nova.beauty','Nova Beauty','Make-up, skincare et astuces beauté, sans filtre de jugement 💄'),
    ('nova.fashion','Nova Fashion','Tendances, looks et streetwear d''ici et d''ailleurs 👗'),
    ('nova.gaming','Nova Gaming','Jeux, défis, setups et culture gamer 🎮'),
    ('nova.food','Nova Food','Recettes faciles et saveurs du monde 🍜'),
    ('nova.animals','Nova Animals','Les animaux les plus mignons (et les plus drôles) 🐾'),
    ('nova.buzz','Nova Buzz','Ce dont tout le monde parle, en version légère ⚡'),
    ('nova.sport','Nova Sport','Sport, motivation et grands moments ⚽'),
    ('nova.travel','Nova Travel','Destinations, bons plans et rencontres autour du monde ✈️'),
    ('nova.music','Nova Music','Sons, artistes et playlists sans frontières 🎧'),
    ('nova.world','Nova World','Cultures, langues et curiosités du monde 🌐')
  ) AS t(handle, display, bio)
  LOOP
    SELECT id INTO nid FROM profiles WHERE username = r.handle;
    IF nid IS NULL THEN
      nid := gen_random_uuid();
      INSERT INTO profiles(id, username, display_name, bio, avatar_url, is_editorial, managed_by, is_verified, language)
      VALUES (nid, r.handle, r.display, r.bio, base || r.handle || '.jpg', true, owner_id, true, 'fr');
    ELSIF NOT EXISTS (SELECT 1 FROM profiles WHERE id = nid AND is_editorial AND managed_by = owner_id) THEN
      RAISE EXCEPTION 'handle_taken_by_user: %', r.handle;
    END IF;
    INSERT INTO editorial_profiles(handle, display_name, bio, avatar_url, profile_id)
    VALUES (r.handle, r.display, r.bio, base || r.handle || '.jpg', nid)
    ON CONFLICT (handle) DO UPDATE SET profile_id = EXCLUDED.profile_id, display_name = EXCLUDED.display_name,
      bio = EXCLUDED.bio, avatar_url = EXCLUDED.avatar_url;
  END LOOP;
END $$;

-- Rollback (manual):
--   DELETE FROM profiles WHERE is_editorial AND username IN (...12 handles...);   -- cascades editorial_profiles
--   DELETE FROM app_roles WHERE role = 'owner';
--   UPDATE profiles SET username = 'userefc1b1a76c', display_name = NULL, is_verified = false WHERE id = 'efc1b1a7-6cd7-476f-b095-d97fac0a4dfd';
