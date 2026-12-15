-- 2026-11-14 (build 3, "Meet Beyond Borders"): spoken and learning languages on profiles.
-- Additive only: two new columns with empty defaults, no existing data changed.
-- timezone becomes editable by its owner so the "local time" shown to others stays accurate
-- after a move (it was set once at sign-up).

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS spoken_languages text[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS learning_languages text[] NOT NULL DEFAULT '{}';

ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_spoken_languages_check;
ALTER TABLE public.profiles ADD CONSTRAINT profiles_spoken_languages_check
  CHECK (cardinality(spoken_languages) <= 6
         AND array_to_string(spoken_languages, ',') ~ '^([a-z]{2,3}(,[a-z]{2,3})*)?$');

ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_learning_languages_check;
ALTER TABLE public.profiles ADD CONSTRAINT profiles_learning_languages_check
  CHECK (cardinality(learning_languages) <= 4
         AND array_to_string(learning_languages, ',') ~ '^([a-z]{2,3}(,[a-z]{2,3})*)?$');

ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_timezone_len_check;
ALTER TABLE public.profiles ADD CONSTRAINT profiles_timezone_len_check
  CHECK (timezone IS NULL OR char_length(timezone) <= 64);

GRANT UPDATE (spoken_languages, learning_languages, timezone) ON public.profiles TO authenticated;

CREATE INDEX IF NOT EXISTS profiles_spoken_languages_idx ON public.profiles USING gin (spoken_languages);
CREATE INDEX IF NOT EXISTS profiles_learning_languages_idx ON public.profiles USING gin (learning_languages);
CREATE INDEX IF NOT EXISTS profiles_country_idx ON public.profiles (country);
