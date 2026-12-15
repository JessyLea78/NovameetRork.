-- NovaGames v4: card games (Crazy Eights / « 8 américain » and Nova Color) in online rooms.
-- Additive only: widens the allowed game list.

ALTER TABLE public.game_rooms DROP CONSTRAINT IF EXISTS game_rooms_game_check;
ALTER TABLE public.game_rooms ADD CONSTRAINT game_rooms_game_check
  CHECK (game = ANY (ARRAY['ludo','snakes_ladders','checkers','memory','quiz','snake','2048','hangman','petitbac','dominoes','crazy_eights','novacolor']));
