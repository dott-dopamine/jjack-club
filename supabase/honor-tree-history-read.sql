-- Authenticated history read; only finalized monthly winners are returned, never account IDs.
CREATE OR REPLACE FUNCTION public.jjack_honor_history(p_token text)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' AS $fn$
DECLARE aid uuid; history jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM jjack_private.rollout WHERE singleton AND member_access) THEN RETURN jsonb_build_object('ok',false,'code','closed'); END IF;
 aid:=jjack_private.session_account(p_token);
 IF aid IS NULL THEN RETURN jsonb_build_object('ok',false,'code','session_invalid'); END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('month',to_char(r.month_start,'YYYY-MM'),'closed_at',r.closed_at,'categories',
  (SELECT jsonb_object_agg(c.key,(SELECT coalesce(jsonb_agg((e-'account_id')||jsonb_build_object('self',e->>'account_id'=aid::text)),'[]'::jsonb) FROM jsonb_array_elements(c.value) e WHERE e->>'rank'='1')) FROM jsonb_each(r.rankings) c)) ORDER BY r.month_start DESC),'[]'::jsonb)
 INTO history FROM (SELECT * FROM jjack_private.honor_monthly_records ORDER BY month_start DESC LIMIT 12) r;
 RETURN jsonb_build_object('ok',true,'period','history','months',history);
END $fn$;
REVOKE ALL ON FUNCTION public.jjack_honor_history(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.jjack_honor_history(text) TO service_role;
