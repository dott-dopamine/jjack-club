-- Phase 2: private eligibility and transition preview only. No inventory or appearance writes.
-- Winner formula is the same as honor-tree-ranking.sql; preserve account UUID internally.
CREATE OR REPLACE FUNCTION jjack_private.honor_current_winners(p_period text)
RETURNS TABLE(category text, account_id uuid, score bigint)
LANGUAGE sql STABLE SET search_path TO '' AS $fn$
WITH period AS (
 SELECT CASE WHEN p_period='monthly' THEN date_trunc('month',now() AT TIME ZONE 'Asia/Seoul') AT TIME ZONE 'Asia/Seoul' ELSE '-infinity'::timestamptz END AS start_at
), members AS (
 SELECT a.id,a.nickname,coalesce(ap.equipped,'{}'::jsonb) look FROM jjack_private.accounts a LEFT JOIN jjack_private.appearance ap ON ap.account_id=a.id
 WHERE NOT a.is_test AND jjack_private.account_eligible(a.id) AND NOT jjack_private.cpu_is_agent(a.id)
), official AS (
 SELECT m.id FROM jjack_private.matches m WHERE m.phase='ended' AND m.rewards_settled_at IS NOT NULL
 AND (SELECT count(*) FROM jjack_private.match_players p WHERE p.match_id=m.id)=m.capacity
 AND NOT EXISTS(SELECT 1 FROM jjack_private.match_players p LEFT JOIN jjack_private.accounts a ON a.id=p.account_id WHERE p.match_id=m.id AND (a.id IS NULL OR a.is_test OR jjack_private.cpu_is_agent(p.account_id)))
 AND NOT EXISTS(SELECT 1 FROM jjack_private.match_cpu_config c WHERE c.match_id=m.id)
 AND NOT EXISTS(SELECT 1 FROM jjack_private.admin_audit au WHERE au.action='economy_repeat_guard' AND au.detail->>'match_id'=m.id::text)
), g AS (
 SELECT g.* FROM jjack_private.game_results g JOIN official o ON o.id=g.game_id JOIN members m ON m.id=g.account_id CROSS JOIN period p
 WHERE g.kind='online' AND NOT g.cpu_mixed AND g.outcome IN ('win','loss','draw') AND g.finished_at>=p.start_at
), hand_scores AS (
 SELECT g.account_id,(w.r->>'score')::int+coalesce((w.r->>'dealer_bonus')::int,0) score
 FROM g JOIN jjack_private.match_series_hands h ON h.match_id=g.game_id JOIN jjack_private.match_players p ON p.match_id=g.game_id AND p.account_id=g.account_id
 CROSS JOIN LATERAL jsonb_array_elements(coalesce(h.result->'winners',jsonb_build_array(h.result))) w(r)
 WHERE g.series_final_points IS NOT NULL AND w.r->>'kind' IN ('ron','tsumo') AND (w.r->>'winner')::int=p.seat
 UNION ALL SELECT account_id,score+dealer_bonus FROM g WHERE series_final_points IS NULL AND outcome='win'
), gs AS (
 SELECT account_id,count(*) games,count(*) FILTER(WHERE outcome='win') wins FROM g GROUP BY account_id
), hs AS (SELECT account_id,max(score) best FROM hand_scores GROUP BY account_id),
 ds AS (SELECT mp.account_id,count(*) n FROM jjack_private.mission_progress mp JOIN jjack_private.mission_catalog mc USING(mission_id) CROSS JOIN period p WHERE mp.completed_at>=p.start_at GROUP BY mp.account_id),
 cs AS (SELECT i.account_id,count(*) n FROM jjack_private.inventory i JOIN jjack_private.catalog c USING(item_id) CROSS JOIN period p WHERE i.acquired_at>=p.start_at AND c.price>0 AND c.rarity IN ('일반','희귀','영웅','전설') GROUP BY i.account_id),
 values_by_member AS (
 SELECT m.id,m.nickname,m.look,coalesce(gs.games,0) games,coalesce(gs.wins,0) wins,v.category,v.score
 FROM members m LEFT JOIN gs ON gs.account_id=m.id LEFT JOIN hs ON hs.account_id=m.id LEFT JOIN ds ON ds.account_id=m.id LEFT JOIN cs ON cs.account_id=m.id
 CROSS JOIN LATERAL (VALUES ('overall',CASE WHEN gs.games>=5 THEN gs.games+3*gs.wins+100*gs.wins/(gs.games+10) ELSE 0 END),('wins',coalesce(gs.wins,0)),('score',coalesce(hs.best,0)),('play',coalesce(gs.games,0)),('missions',coalesce(ds.n,0)),('collection',coalesce(cs.n,0))) v(category,score)
 WHERE v.score>0
), ranked AS (
 SELECT *,rank() OVER(PARTITION BY category ORDER BY score DESC) AS position FROM values_by_member
)
SELECT r.category,r.id,r.score::bigint FROM ranked r
WHERE p_period IN ('monthly','all') AND r.position=1
$fn$;
REVOKE ALL ON FUNCTION jjack_private.honor_current_winners(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION jjack_private.honor_current_winners(text) TO service_role;

-- No rows are seeded. Each period/category requires an explicit approved mapping.
CREATE TABLE IF NOT EXISTS jjack_private.honor_item_rules (
 period text NOT NULL CHECK(period IN ('monthly','all')),
 category text NOT NULL CHECK(category IN ('overall','wins','score','play','missions','collection')),
 item_id text NOT NULL REFERENCES jjack_private.catalog(item_id),
 enabled boolean NOT NULL DEFAULT false,
 PRIMARY KEY(period,category,item_id)
);
ALTER TABLE jjack_private.honor_item_rules ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE jjack_private.honor_item_rules FROM PUBLIC,anon,authenticated;

-- Future honor-only grants are separate from permanent inventory. No grant writer yet.
CREATE TABLE IF NOT EXISTS jjack_private.honor_item_entitlements (
 account_id uuid NOT NULL REFERENCES jjack_private.accounts(id),
 item_id text NOT NULL REFERENCES jjack_private.catalog(item_id),
 granted_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(account_id,item_id)
);
ALTER TABLE jjack_private.honor_item_entitlements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE jjack_private.honor_item_entitlements FROM PUBLIC,anon,authenticated;

-- Pure comparison. Deduplicate by account/item so overlapping sources never revoke
-- an item while another mapped first-place qualification still exists.
CREATE OR REPLACE FUNCTION jjack_private.honor_entitlement_diff(p_desired jsonb,p_existing jsonb)
RETURNS TABLE(account_id uuid,item_id text,transition text)
LANGUAGE sql IMMUTABLE SET search_path TO '' AS $fn$
WITH d AS (
 SELECT DISTINCT x.account_id,x.item_id FROM jsonb_to_recordset(p_desired) AS x(account_id uuid,item_id text)
 WHERE x.account_id IS NOT NULL AND x.item_id IS NOT NULL
), e AS (
 SELECT DISTINCT x.account_id,x.item_id FROM jsonb_to_recordset(p_existing) AS x(account_id uuid,item_id text)
 WHERE x.account_id IS NOT NULL AND x.item_id IS NOT NULL
)
SELECT coalesce(d.account_id,e.account_id),coalesce(d.item_id,e.item_id),
 CASE WHEN e.account_id IS NULL THEN 'grant' WHEN d.account_id IS NULL THEN 'revoke' ELSE 'keep' END
FROM d FULL JOIN e USING(account_id,item_id)
$fn$;
REVOKE ALL ON FUNCTION jjack_private.honor_entitlement_diff(jsonb,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION jjack_private.honor_entitlement_diff(jsonb,jsonb) TO service_role;

-- Read-only preview: never writes inventory, appearance, wallet or entitlement rows.
-- Only explicitly enabled, approved, published, free special items qualify.
CREATE OR REPLACE FUNCTION jjack_private.honor_entitlement_preview()
RETURNS TABLE(account_id uuid,item_id text,transition text)
LANGUAGE sql STABLE SET search_path TO '' AS $fn$
WITH winners AS (
 SELECT 'monthly'::text period,w.* FROM jjack_private.honor_current_winners('monthly') w
 UNION ALL SELECT 'all'::text,w.* FROM jjack_private.honor_current_winners('all') w
), desired AS (
 SELECT DISTINCT w.account_id,r.item_id FROM winners w
 JOIN jjack_private.honor_item_rules r ON r.period=w.period AND r.category=w.category AND r.enabled
 JOIN jjack_private.catalog c USING(item_id)
 JOIN jjack_private.item_art a USING(item_id)
 WHERE c.approved AND c.price=0 AND c.rarity='특별' AND a.published IS NOT NULL
), d AS (
 SELECT coalesce(jsonb_agg(to_jsonb(desired)),'[]'::jsonb) items FROM desired
), e AS (
 SELECT coalesce(jsonb_agg(jsonb_build_object('account_id',x.account_id,'item_id',x.item_id)),'[]'::jsonb) items FROM jjack_private.honor_item_entitlements x
)
SELECT x.* FROM d CROSS JOIN e CROSS JOIN LATERAL jjack_private.honor_entitlement_diff(d.items,e.items) x
$fn$;
REVOKE ALL ON FUNCTION jjack_private.honor_entitlement_preview() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION jjack_private.honor_entitlement_preview() TO service_role;
GRANT SELECT ON jjack_private.honor_item_rules,jjack_private.honor_item_entitlements TO service_role;
