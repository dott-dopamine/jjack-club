-- Monthly honor archive; preserves all tied ranks, no inventory or wallet changes.
-- First archive: December 2026. KST first-day closing window 00:05–00:59.
CREATE TABLE IF NOT EXISTS jjack_private.honor_monthly_records (
 month_start date PRIMARY KEY CHECK (extract(day FROM month_start)=1),
 closed_at timestamptz NOT NULL,
 rankings jsonb NOT NULL CHECK (jsonb_typeof(rankings)='object')
);
ALTER TABLE jjack_private.honor_monthly_records ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE jjack_private.honor_monthly_records FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION jjack_private.honor_monthly_snapshot(p_month date,p_cutoff timestamptz)
RETURNS jsonb LANGUAGE sql STABLE SET search_path TO '' AS $fn$
WITH period AS (
 SELECT (p_month::timestamp AT TIME ZONE 'Asia/Seoul') AS start_at, ((p_month+interval '1 month') AT TIME ZONE 'Asia/Seoul') AS end_at
), members AS (
 SELECT a.id,a.nickname,coalesce(ap.equipped,'{}'::jsonb) look FROM jjack_private.accounts a LEFT JOIN jjack_private.appearance ap ON ap.account_id=a.id
 WHERE NOT a.is_test AND jjack_private.account_eligible(a.id) AND NOT jjack_private.cpu_is_agent(a.id)
), official AS (
 SELECT m.id FROM jjack_private.matches m WHERE m.phase='ended' AND m.rewards_settled_at IS NOT NULL AND m.rewards_settled_at<=p_cutoff
 AND (SELECT count(*) FROM jjack_private.match_players p WHERE p.match_id=m.id)=m.capacity
 AND NOT EXISTS(SELECT 1 FROM jjack_private.match_players p LEFT JOIN jjack_private.accounts a ON a.id=p.account_id WHERE p.match_id=m.id AND (a.id IS NULL OR a.is_test OR jjack_private.cpu_is_agent(p.account_id)))
 AND NOT EXISTS(SELECT 1 FROM jjack_private.match_cpu_config c WHERE c.match_id=m.id)
 AND NOT EXISTS(SELECT 1 FROM jjack_private.admin_audit au WHERE au.action='economy_repeat_guard' AND au.detail->>'match_id'=m.id::text)
), g AS (
 SELECT g.* FROM jjack_private.game_results g JOIN official o ON o.id=g.game_id JOIN members m ON m.id=g.account_id CROSS JOIN period p
 WHERE g.kind='online' AND NOT g.cpu_mixed AND g.outcome IN ('win','loss','draw') AND g.finished_at>=p.start_at AND g.finished_at<p.end_at AND g.finished_at<=p_cutoff
), hand_scores AS (
 SELECT g.account_id,(w.r->>'score')::int+coalesce((w.r->>'dealer_bonus')::int,0) score
 FROM g JOIN jjack_private.match_series_hands h ON h.match_id=g.game_id JOIN jjack_private.match_players p ON p.match_id=g.game_id AND p.account_id=g.account_id
 CROSS JOIN LATERAL jsonb_array_elements(coalesce(h.result->'winners',jsonb_build_array(h.result))) w(r)
 WHERE g.series_final_points IS NOT NULL AND w.r->>'kind' IN ('ron','tsumo') AND (w.r->>'winner')::int=p.seat
 UNION ALL SELECT account_id,score+dealer_bonus FROM g WHERE series_final_points IS NULL AND outcome='win'
), gs AS (
 SELECT account_id,count(*) games,count(*) FILTER(WHERE outcome='win') wins FROM g GROUP BY account_id
), hs AS (SELECT account_id,max(score) best FROM hand_scores GROUP BY account_id),
 ds AS (SELECT mp.account_id,count(*) n FROM jjack_private.mission_progress mp JOIN jjack_private.mission_catalog mc USING(mission_id) CROSS JOIN period p WHERE mp.completed_at>=p.start_at AND mp.completed_at<p.end_at AND mp.completed_at<=p_cutoff GROUP BY mp.account_id),
 cs AS (SELECT i.account_id,count(*) n FROM jjack_private.inventory i JOIN jjack_private.catalog c USING(item_id) CROSS JOIN period p WHERE i.acquired_at>=p.start_at AND i.acquired_at<p.end_at AND i.acquired_at<=p_cutoff AND c.price>0 AND c.rarity IN ('일반','희귀','영웅','전설') GROUP BY i.account_id),
 values_by_member AS (
 SELECT m.id,m.nickname,m.look,coalesce(gs.games,0) games,coalesce(gs.wins,0) wins,v.category,v.score
 FROM members m LEFT JOIN gs ON gs.account_id=m.id LEFT JOIN hs ON hs.account_id=m.id LEFT JOIN ds ON ds.account_id=m.id LEFT JOIN cs ON cs.account_id=m.id
 CROSS JOIN LATERAL (VALUES ('overall',CASE WHEN gs.games>=5 THEN gs.games+3*gs.wins+100*gs.wins/(gs.games+10) ELSE 0 END),('wins',coalesce(gs.wins,0)),('score',coalesce(hs.best,0)),('play',coalesce(gs.games,0)),('missions',coalesce(ds.n,0)),('collection',coalesce(cs.n,0))) v(category,score)
 WHERE v.score>0
), ranked AS (
 SELECT *,rank() OVER(PARTITION BY category ORDER BY score DESC) AS position FROM values_by_member

), cats AS (
 SELECT c.category,coalesce((SELECT jsonb_agg(jsonb_build_object('account_id',r.id,'rank',r.position,'nickname',r.nickname,'score',r.score,'games',r.games,'wins',r.wins) ORDER BY r.position,r.nickname,r.id) FROM ranked r WHERE r.category=c.category AND r.position<=10),'[]'::jsonb) AS top
 FROM (VALUES ('overall'),('wins'),('score'),('play'),('missions'),('collection')) c(category)
)
SELECT jsonb_object_agg(category,top) FROM cats
$fn$;
CREATE OR REPLACE FUNCTION jjack_private.honor_close_previous_month()
RETURNS boolean LANGUAGE plpgsql SET search_path TO '' AS $fn$
DECLARE kst timestamp:=statement_timestamp() AT TIME ZONE 'Asia/Seoul';
 m date:=(date_trunc('month',kst)-interval '1 month')::date;
 n integer;
BEGIN
 IF extract(day FROM kst)<>1 OR kst::time<time '00:05' OR kst::time>=time '01:00' OR m<date '2026-12-01' THEN RETURN false; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('jjack-honor-monthly-close',0));
 IF EXISTS(SELECT 1 FROM jjack_private.honor_monthly_records WHERE month_start=m) THEN RETURN false; END IF;
 INSERT INTO jjack_private.honor_monthly_records(month_start,closed_at,rankings)
 VALUES(m,statement_timestamp(),jjack_private.honor_monthly_snapshot(m,statement_timestamp()))
 ON CONFLICT(month_start) DO NOTHING;
 GET DIAGNOSTICS n=ROW_COUNT;
 RETURN n=1;
END $fn$;
REVOKE ALL ON FUNCTION jjack_private.honor_monthly_snapshot(date,timestamptz) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION jjack_private.honor_close_previous_month() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION jjack_private.honor_monthly_snapshot(date,timestamptz) TO service_role;
-- UTC 15:05–15:55 = KST 00:05–00:55 next day. Function only closes on KST day 1.
SELECT cron.schedule('jjack-honor-monthly-close','5-55/5 15 * * *',$job$SELECT jjack_private.honor_close_previous_month()$job$);
