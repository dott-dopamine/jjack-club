-- Applied to Supabase migration 20261214140032.
-- Both private functions are invoked by the existing server-only match portal.
-- Preserve denial for PUBLIC, anon and authenticated.
GRANT EXECUTE ON FUNCTION jjack_private.match_react(uuid,uuid,integer), jjack_private.series_finish_all_ron(uuid) TO service_role;
