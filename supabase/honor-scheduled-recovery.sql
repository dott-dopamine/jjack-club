-- jjack_honor_scheduled_recovery (20261215000645)
-- Honor automation: periodic reconciliation, transactional failure recovery, bounded status.
CREATE TABLE IF NOT EXISTS jjack_private.honor_run_status (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
 last_run_at timestamptz,
 last_success_at timestamptz,
 last_failure_at timestamptz,
 consecutive_failures integer NOT NULL DEFAULT 0 CHECK(consecutive_failures>=0),
 last_error_code text,
 last_result jsonb NOT NULL DEFAULT '{"status":"not_run"}'::jsonb
);
ALTER TABLE jjack_private.honor_run_status ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON jjack_private.honor_run_status FROM PUBLIC,anon,authenticated,service_role;
GRANT SELECT ON jjack_private.honor_run_status TO service_role;
INSERT INTO jjack_private.honor_run_status(singleton) VALUES(true) ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION jjack_private.honor_run_scheduled()
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' SET lock_timeout TO '3s' AS $fn$
DECLARE r jsonb; err text; started timestamptz:=clock_timestamp(); outcome text;
BEGIN
 IF NOT pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended('jjack-honor-scheduled',0)) THEN
  RETURN jsonb_build_object('ok',true,'status','busy');
 END IF;
 -- A subtransaction rolls back ALL reconciliation writes if a grant or revoke fails.
 BEGIN
  r:=jjack_private.honor_reconcile();
  IF r->>'status'='complete' AND coalesce((r->>'skipped')::int,0)>0 THEN
   RAISE EXCEPTION USING ERRCODE='P0001',MESSAGE='incomplete honor reconciliation';
  END IF;
 EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS err=RETURNED_SQLSTATE;
  r:=jsonb_build_object('ok',false,'status','failed','error_code',err);
 END;
 outcome:=r->>'status';
 UPDATE jjack_private.honor_run_status SET
 last_run_at=started,
 last_success_at=CASE WHEN outcome='complete' THEN clock_timestamp() ELSE last_success_at END,
 last_failure_at=CASE WHEN outcome='failed' THEN clock_timestamp() ELSE last_failure_at END,
 consecutive_failures=CASE WHEN outcome='failed' THEN least(consecutive_failures::bigint+1,2147483647)::int WHEN outcome='complete' THEN 0 ELSE consecutive_failures END,
 last_error_code=CASE WHEN outcome='failed' THEN err WHEN outcome='complete' THEN NULL ELSE last_error_code END,
 last_result=r WHERE singleton;
 RETURN r;
END $fn$;
REVOKE ALL ON FUNCTION jjack_private.honor_run_scheduled() FROM PUBLIC,anon,authenticated,service_role;
-- No enable operation here: the existing lifecycle control remains false.
-- Existing monthly archive cron is independent and unchanged.
SELECT cron.schedule('jjack-honor-reconcile','*/5 * * * *',$job$SELECT jjack_private.honor_run_scheduled()$job$);

-- jjack_honor_admin_run_status (20261215000725)
CREATE OR REPLACE FUNCTION public.jjack_honor_admin(p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.dott_admin_members WHERE user_id=p_actor AND role='owner') THEN
  RAISE EXCEPTION 'Not authorized' USING errcode='42501';
 END IF;
 RETURN jsonb_build_object(
 'ok',true,
 'automation',(SELECT to_jsonb(s)-'singleton' FROM jjack_private.honor_run_status s WHERE singleton),
 'enabled',coalesce((SELECT enabled FROM jjack_private.honor_lifecycle_control WHERE singleton),false),
 'winners',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.period,x.category,x.nickname),'[]'::jsonb) FROM (
  SELECT 'monthly'::text period,w.category,w.score,a.nickname FROM jjack_private.honor_current_winners('monthly') w JOIN jjack_private.accounts a ON a.id=w.account_id
  UNION ALL SELECT 'all',w.category,w.score,a.nickname FROM jjack_private.honor_current_winners('all') w JOIN jjack_private.accounts a ON a.id=w.account_id
 ) x),
 'rules',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.period,x.category,x.name),'[]'::jsonb) FROM (
  SELECT r.period,r.category,r.item_id,c.name,r.enabled,
  coalesce(NOT c.approved AND c.price=0 AND c.rarity='특별' AND c.item_id<>'newbie_sparrow_badge' AND a.published_at IS NOT NULL AND jsonb_typeof(a.published)='object' AND a.published<>'{}'::jsonb,false) AS design_ready
  FROM jjack_private.honor_item_rules r JOIN jjack_private.catalog c USING(item_id) LEFT JOIN jjack_private.item_art a USING(item_id)
 ) x),
 'holders',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.granted_at DESC,x.nickname),'[]'::jsonb) FROM (
  SELECT a.nickname,c.name,h.granted_at,coalesce(ap.equipped @> jsonb_build_object(c.slot,c.item_id),false) AS equipped
  FROM jjack_private.honor_item_entitlements h JOIN jjack_private.accounts a ON a.id=h.account_id JOIN jjack_private.catalog c USING(item_id)
  LEFT JOIN jjack_private.appearance ap ON ap.account_id=h.account_id
 ) x),
 'preview',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.transition,x.nickname,x.name),'[]'::jsonb) FROM (
  SELECT a.nickname,c.name,p.transition FROM jjack_private.honor_entitlement_preview() p JOIN jjack_private.accounts a ON a.id=p.account_id JOIN jjack_private.catalog c USING(item_id)
 ) x),
 'history',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC,x.id DESC),'[]'::jsonb) FROM (
  SELECT e.id,e.created_at,coalesce(a.nickname,'탈퇴 회원') nickname,coalesce(c.name,e.item_id) name,e.action,e.unequipped,e.permanent_owned
  FROM jjack_private.honor_item_events e LEFT JOIN jjack_private.accounts a ON a.id=e.account_id LEFT JOIN jjack_private.catalog c USING(item_id)
  ORDER BY e.created_at DESC,e.id DESC LIMIT 100
 ) x),
 'archives',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.month_start DESC),'[]'::jsonb) FROM (
  SELECT r.month_start,r.closed_at,(SELECT coalesce(jsonb_agg(jsonb_build_object('category',k.key,'nickname',w->>'nickname','score',w->'score')),'[]'::jsonb) FROM jsonb_each(r.rankings) k CROSS JOIN LATERAL jsonb_array_elements(k.value) w WHERE w->>'rank'='1') AS winners
  FROM jjack_private.honor_monthly_records r ORDER BY r.month_start DESC LIMIT 12
 ) x)
 );
END $function$;
