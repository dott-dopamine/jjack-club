-- jjack_honor_monthly_champion_change_driven (20261215080100)
-- Monthly championship: previous finalized month, current all-time leader.
CREATE OR REPLACE FUNCTION jjack_private.honor_monthly_champions(p_month date)
RETURNS TABLE(category text,account_id uuid,score bigint) LANGUAGE sql STABLE SET search_path TO '' AS $fn$
 SELECT k.key,a.id,(w->>'score')::bigint FROM jjack_private.honor_monthly_records r
 CROSS JOIN LATERAL jsonb_each(r.rankings) k CROSS JOIN LATERAL jsonb_array_elements(k.value) w
 JOIN jjack_private.accounts a ON a.id=(w->>'account_id')::uuid
 WHERE r.month_start=p_month AND w->>'rank'='1' AND NOT a.is_test AND jjack_private.account_eligible(a.id) AND NOT jjack_private.cpu_is_agent(a.id)
$fn$;
REVOKE ALL ON FUNCTION jjack_private.honor_monthly_champions(date) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION jjack_private.honor_monthly_champions(date) TO service_role;
CREATE OR REPLACE FUNCTION jjack_private.honor_entitlement_preview()
 RETURNS TABLE(account_id uuid, item_id text, transition text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
WITH winners AS (
 SELECT 'monthly'::text period,w.* FROM jjack_private.honor_monthly_champions((date_trunc('month',now() AT TIME ZONE 'Asia/Seoul')-interval '1 month')::date) w
 UNION ALL SELECT 'all'::text,w.* FROM jjack_private.honor_current_winners('all') w
), desired AS (
 SELECT DISTINCT w.account_id,r.item_id FROM winners w
 JOIN jjack_private.honor_item_rules r ON r.period=w.period AND r.category=w.category AND r.enabled
 JOIN jjack_private.catalog c USING(item_id)
 JOIN jjack_private.item_art a USING(item_id)
 WHERE r.approved_art_hash=jjack_private.honor_art_hash(c.item_id) AND NOT c.approved AND c.price=0 AND c.rarity='특별' AND c.item_id <> 'newbie_sparrow_badge' AND a.published IS NOT NULL AND a.published_at IS NOT NULL AND jsonb_typeof(a.published)='object' AND a.published<>'{}'::jsonb
), d AS (
 SELECT coalesce(jsonb_agg(to_jsonb(desired)),'[]'::jsonb) items FROM desired
), e AS (
 SELECT coalesce(jsonb_agg(jsonb_build_object('account_id',x.account_id,'item_id',x.item_id)),'[]'::jsonb) items FROM jjack_private.honor_item_entitlements x
)
SELECT x.* FROM d CROSS JOIN e CROSS JOIN LATERAL jjack_private.honor_entitlement_diff(d.items,e.items) x
$function$;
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
 'champion_month',to_char((date_trunc('month',now() AT TIME ZONE 'Asia/Seoul')-interval '1 month')::date,'YYYY-MM'),
 'champions',(SELECT coalesce(jsonb_agg(jsonb_build_object('category',w.category,'score',w.score,'nickname',a.nickname) ORDER BY w.category,a.nickname),'[]'::jsonb) FROM jjack_private.honor_monthly_champions((date_trunc('month',now() AT TIME ZONE 'Asia/Seoul')-interval '1 month')::date) w JOIN jjack_private.accounts a ON a.id=w.account_id),
 'candidates',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name),'[]'::jsonb) FROM (SELECT c.item_id,c.name,c.slot,jjack_private.honor_art_hash(c.item_id) art_hash,coalesce(a.draft IS NOT NULL,false) has_draft FROM jjack_private.catalog c LEFT JOIN jjack_private.item_art a USING(item_id) WHERE c.rarity='특별' AND c.price=0 AND NOT c.approved AND c.item_id<>'newbie_sparrow_badge') x),
 'rule_history',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC),'[]'::jsonb) FROM (SELECT detail,created_at FROM jjack_private.admin_audit WHERE action='honor_rule_save' ORDER BY created_at DESC LIMIT 50)x),
 'automation',(SELECT to_jsonb(s)-'singleton' FROM jjack_private.honor_run_status s WHERE singleton),
 'enabled',coalesce((SELECT enabled FROM jjack_private.honor_lifecycle_control WHERE singleton),false),
 'winners',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.period,x.category,x.nickname),'[]'::jsonb) FROM (
  SELECT 'monthly'::text period,w.category,w.score,a.nickname FROM jjack_private.honor_current_winners('monthly') w JOIN jjack_private.accounts a ON a.id=w.account_id
  UNION ALL SELECT 'all',w.category,w.score,a.nickname FROM jjack_private.honor_current_winners('all') w JOIN jjack_private.accounts a ON a.id=w.account_id
 ) x),
 'rules',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.period,x.category,x.name),'[]'::jsonb) FROM (
  SELECT r.period,r.category,r.item_id,c.name,r.enabled,r.approved_art_hash,r.approved_at,
  coalesce(r.approved_art_hash=jjack_private.honor_art_hash(c.item_id),false) AS design_ready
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
CREATE TABLE jjack_private.honor_dirty_sources(source text PRIMARY KEY,revision bigint NOT NULL DEFAULT 1);
ALTER TABLE jjack_private.honor_dirty_sources ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON jjack_private.honor_dirty_sources FROM PUBLIC,anon,authenticated,service_role;
ALTER TABLE jjack_private.honor_run_status ADD COLUMN processed_versions jsonb NOT NULL DEFAULT '{}'::jsonb;
-- Trigger-only private definer, fixed table and no caller-controlled SQL. Public membership writers need not access the queue.
CREATE FUNCTION jjack_private.honor_mark_dirty() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $fn$
BEGIN
 INSERT INTO jjack_private.honor_dirty_sources(source,revision) VALUES(TG_TABLE_SCHEMA||'.'||TG_TABLE_NAME,1)
 ON CONFLICT(source) DO UPDATE SET revision=jjack_private.honor_dirty_sources.revision+1;
 RETURN NULL;
END $fn$;
REVOKE ALL ON FUNCTION jjack_private.honor_mark_dirty() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER honor_dirty_game_results AFTER INSERT OR DELETE OR UPDATE OF kind,game_id,account_id,outcome,score,dealer_bonus,finished_at,series_final_points,cpu_mixed ON jjack_private.game_results FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_matches AFTER INSERT OR DELETE OR UPDATE OF phase,rewards_settled_at,capacity ON jjack_private.matches FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_mission_progress AFTER INSERT OR DELETE OR UPDATE OF completed_at,mission_id,account_id ON jjack_private.mission_progress FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_mission_catalog AFTER INSERT OR DELETE OR UPDATE OF mission_id ON jjack_private.mission_catalog FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_inventory AFTER INSERT OR DELETE OR UPDATE OF account_id,item_id,acquired_at ON jjack_private.inventory FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_catalog AFTER INSERT OR DELETE OR UPDATE OF price,rarity,approved ON jjack_private.catalog FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_item_art AFTER INSERT OR DELETE OR UPDATE OF published,published_at ON jjack_private.item_art FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_accounts AFTER INSERT OR DELETE OR UPDATE OF status,is_test,dott_member_id ON jjack_private.accounts FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_cpu_agents AFTER INSERT OR DELETE OR UPDATE OF account_id ON jjack_private.cpu_agents FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_attendance_members AFTER INSERT OR DELETE OR UPDATE OF member_status ON public.attendance_members FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_honor_monthly_records AFTER INSERT OR DELETE OR UPDATE OF rankings,month_start ON jjack_private.honor_monthly_records FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_honor_item_rules AFTER INSERT OR DELETE OR UPDATE OF enabled,approved_art_hash,period,category,item_id ON jjack_private.honor_item_rules FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_honor_lifecycle_control AFTER INSERT OR DELETE OR UPDATE OF enabled ON jjack_private.honor_lifecycle_control FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_match_players AFTER INSERT OR DELETE OR UPDATE OF account_id,match_id,seat ON jjack_private.match_players FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_match_cpu_config AFTER INSERT OR DELETE OR UPDATE OF match_id ON jjack_private.match_cpu_config FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_match_series_hands AFTER INSERT OR DELETE OR UPDATE OF result,match_id ON jjack_private.match_series_hands FOR EACH STATEMENT EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_guard_insert AFTER INSERT ON jjack_private.admin_audit FOR EACH ROW WHEN (NEW.action='economy_repeat_guard') EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_guard_update AFTER UPDATE ON jjack_private.admin_audit FOR EACH ROW WHEN (OLD.action='economy_repeat_guard' OR NEW.action='economy_repeat_guard') EXECUTE FUNCTION jjack_private.honor_mark_dirty();
CREATE TRIGGER honor_dirty_guard_delete AFTER DELETE ON jjack_private.admin_audit FOR EACH ROW WHEN (OLD.action='economy_repeat_guard') EXECUTE FUNCTION jjack_private.honor_mark_dirty();
INSERT INTO jjack_private.honor_dirty_sources(source) VALUES('initial_policy_change');
CREATE OR REPLACE FUNCTION jjack_private.honor_run_scheduled()
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' SET lock_timeout TO '3s' AS $fn$
DECLARE r jsonb; err text; started timestamptz:=clock_timestamp(); outcome text; versions jsonb; prior jjack_private.honor_run_status%rowtype; kst timestamp:=now() AT TIME ZONE 'Asia/Seoul'; prev_month date:=(date_trunc('month',kst)-interval '1 month')::date;
BEGIN
 IF NOT pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended('jjack-honor-scheduled',0)) THEN RETURN jsonb_build_object('ok',true,'status','busy'); END IF;
 SELECT * INTO prior FROM jjack_private.honor_run_status WHERE singleton;
 IF NOT EXISTS(SELECT 1 FROM jjack_private.honor_lifecycle_control WHERE singleton AND enabled) THEN
  r:=jsonb_build_object('ok',true,'status','disabled','granted',0,'revoked',0,'unequipped',0);
 ELSE
  SELECT coalesce(jsonb_object_agg(source,revision),'{}'::jsonb) INTO versions FROM jjack_private.honor_dirty_sources;
  IF prev_month>=date '2026-12-01' AND EXISTS(SELECT 1 FROM jjack_private.honor_item_rules WHERE period='monthly' AND enabled) AND NOT EXISTS(SELECT 1 FROM jjack_private.honor_monthly_records WHERE month_start=prev_month) THEN
   IF extract(day FROM kst)=1 AND kst::time<time '01:00' THEN r:=jsonb_build_object('ok',true,'status','waiting_archive');
   ELSE err:='P0001';r:=jsonb_build_object('ok',false,'status','failed','error_code',err,'reason','missing_monthly_archive'); END IF;
  ELSIF versions=prior.processed_versions AND prior.consecutive_failures=0 AND (prior.last_success_at AT TIME ZONE 'Asia/Seoul')::date=kst::date THEN
   r:=jsonb_build_object('ok',true,'status','idle');
  ELSE
   BEGIN
    r:=jjack_private.honor_reconcile();
    IF r->>'status'='complete' AND coalesce((r->>'skipped')::int,0)>0 THEN RAISE EXCEPTION USING ERRCODE='P0001',MESSAGE='incomplete honor reconciliation'; END IF;
   EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS err=RETURNED_SQLSTATE;r:=jsonb_build_object('ok',false,'status','failed','error_code',err); END;
  END IF;
 END IF;
 outcome:=r->>'status';
 UPDATE jjack_private.honor_run_status SET last_run_at=started,
 last_success_at=CASE WHEN outcome='complete' THEN clock_timestamp() ELSE last_success_at END,
 last_failure_at=CASE WHEN outcome='failed' THEN clock_timestamp() ELSE last_failure_at END,
 consecutive_failures=CASE WHEN outcome='failed' THEN least(consecutive_failures::bigint+1,2147483647)::int WHEN outcome='complete' THEN 0 ELSE consecutive_failures END,
 last_error_code=CASE WHEN outcome='failed' THEN err WHEN outcome='complete' THEN NULL ELSE last_error_code END,
 last_result=r,processed_versions=CASE WHEN outcome='complete' THEN versions ELSE processed_versions END WHERE singleton;
 RETURN r;
END $fn$;
REVOKE ALL ON FUNCTION jjack_private.honor_run_scheduled() FROM PUBLIC,anon,authenticated,service_role;
SELECT cron.schedule('jjack-honor-reconcile','* * * * *','SELECT jjack_private.honor_run_scheduled()');
