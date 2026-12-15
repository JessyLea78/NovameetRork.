-- NovaMeet audit 08 (additive): the server-side role used by edge functions (push) must be able
-- to read calls / push tokens and prune dead tokens. Clients keep the restricted grants from 07.
GRANT SELECT, INSERT, UPDATE, DELETE ON public.calls TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.call_signals TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.push_tokens TO service_role;
