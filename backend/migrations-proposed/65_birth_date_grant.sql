-- Build 55 — correction du refus « Action non autorisée » lors de la saisie
-- de la date de naissance.
--
-- Vérification effectuée sur le projet NovaMeet : la politique RLS
-- « private update own » existe déjà et limite UPDATE à auth.uid() = id.
-- En revanche, authenticated n'a aucun privilège UPDATE sur birth_date.
-- Accorder uniquement cette colonne, sans ouvrir les autres données privées.
GRANT UPDATE (birth_date) ON TABLE public.private_profiles TO authenticated;
