-- Honor Tree phase 1: authenticated read-only rankings. No economy writes.
CREATE OR REPLACE FUNCTION jjack_private.honor_rankings(p_account uuid,p_period text)
RETURNS jsonb LANGUAGE sql STABLE SET search_path TO '' AS $fn$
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
), art_items AS (
 SELECT DISTINCT c.item_id
 FROM ranked r CROSS JOIN LATERAL jsonb_each_text(r.look) x(slot,item_id)
 JOIN jjack_private.catalog c ON c.item_id=x.item_id
 WHERE r.position<=10 AND x.slot IN ('hat','acc','clothes','bg','eyes','color')
 AND (c.approved OR c.rarity='특별' OR EXISTS(SELECT 1 FROM jjack_private.inventory i WHERE i.account_id=r.id AND i.item_id=c.item_id))
), cats AS (
 SELECT c.category,coalesce((SELECT jsonb_agg(jsonb_build_object('rank',r.position,'nickname',r.nickname,'look',r.look,'score',r.score,'self',r.id=p_account,'games',r.games,'wins',r.wins) ORDER BY r.position,r.nickname,r.id) FROM ranked r WHERE r.category=c.category AND r.position<=10),'[]'::jsonb) top,
 (SELECT jsonb_build_object('rank',r.position,'score',r.score,'games',r.games,'wins',r.wins) FROM ranked r WHERE r.category=c.category AND r.id=p_account) mine
 FROM (VALUES ('overall'),('wins'),('score'),('play'),('missions'),('collection')) c(category)
)
SELECT jsonb_build_object('ok',true,'period',p_period,'month',to_char(now() AT TIME ZONE 'Asia/Seoul','YYYY-MM'),'test',coalesce((SELECT is_test FROM jjack_private.accounts WHERE id=p_account),false),'art',coalesce((SELECT jsonb_object_agg(a.item_id,a.published) FROM art_items i JOIN jjack_private.item_art a USING(item_id) WHERE a.published IS NOT NULL),'{}'::jsonb),'categories',jsonb_object_agg(category,jsonb_build_object('top',top,'mine',mine))) FROM cats
$fn$;
CREATE OR REPLACE FUNCTION public.jjack_honor_portal(p_token text,p_period text)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' AS $fn$
DECLARE aid uuid;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM jjack_private.rollout WHERE singleton AND member_access) THEN RETURN jsonb_build_object('ok',false,'code','closed'); END IF;
 aid:=jjack_private.session_account(p_token);
 IF aid IS NULL THEN RETURN jsonb_build_object('ok',false,'code','session_invalid'); END IF;
 IF p_period IS NULL OR p_period NOT IN ('monthly','all') THEN RETURN jsonb_build_object('ok',false,'code','invalid'); END IF;
 RETURN jjack_private.honor_rankings(aid,p_period);
END $fn$;
REVOKE ALL ON FUNCTION jjack_private.honor_rankings(uuid,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.jjack_honor_portal(text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.jjack_honor_portal(text,text) TO service_role;
GRANT EXECUTE ON FUNCTION jjack_private.honor_rankings(uuid,text) TO service_role;
