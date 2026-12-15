-- 2026-12-15: Special achievement rewards mapped to verified mission progress.
-- No ranking rights, prices, seed balances, or existing owned items are modified.
CREATE OR REPLACE FUNCTION jjack_private.special_achievement_status(p_account uuid)
RETURNS TABLE(item_id text, condition_text text, target integer, progress bigint)
LANGUAGE sql STABLE SET search_path TO '' AS $function$
 SELECT 'newbie_sparrow_badge'::text,'온라인 대전 10회 정상 완료'::text,10,least(10::bigint,jjack_private.special_online_count(p_account))
 UNION ALL
 SELECT r.item_id,r.condition_text,m.target,least(m.target::bigint,coalesce(p.progress,0))
 FROM (VALUES
 ('elder_sparrow_staff','play100','온라인 대전 150회 정상 완료'),
 ('rainbow_crystal_wings','allwins20','세 룰 각각 화료 20국 (기본·2~3인·4~5인)'),
 ('sparrow_doctor_cap','noassist25','화료 도우미 OFF로 25국 화료'),
 ('sacred_tree_legendary_forest','days90','정상 온라인 대전 완주 날짜 누적 90일')
 ) r(item_id,mission_id,condition_text)
 JOIN jjack_private.mission_catalog m ON m.mission_id=r.mission_id
 LEFT JOIN jjack_private.mission_progress p ON p.mission_id=r.mission_id AND p.account_id=p_account;
$function$;
REVOKE ALL ON FUNCTION jjack_private.special_achievement_status(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION jjack_private.special_achievement_status(uuid) TO service_role;

CREATE OR REPLACE FUNCTION jjack_private.grant_special_achievements(p_account uuid)
RETURNS void LANGUAGE plpgsql SET search_path TO '' AS $function$
BEGIN
 IF NOT jjack_private.account_eligible(p_account) OR jjack_private.cpu_is_agent(p_account) THEN RETURN; END IF;
 INSERT INTO jjack_private.inventory(account_id,item_id)
 SELECT p_account,s.item_id
 FROM jjack_private.special_achievement_status(p_account) s
 JOIN jjack_private.catalog c ON c.item_id=s.item_id AND c.rarity='특별'
 JOIN jjack_private.item_art a ON a.item_id=s.item_id AND a.published IS NOT NULL
 WHERE s.target>0 AND s.progress>=s.target
 AND NOT EXISTS(SELECT 1 FROM jjack_private.honor_item_rules h WHERE h.item_id=s.item_id)
 AND NOT EXISTS(SELECT 1 FROM jjack_private.inventory i WHERE i.account_id=p_account AND i.item_id=s.item_id)
 ON CONFLICT DO NOTHING;
END $function$;

CREATE OR REPLACE FUNCTION jjack_private.refresh_missions(p_account uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
WITH g AS (SELECT * FROM jjack_private.game_results WHERE account_id=p_account AND kind='online' AND outcome IN ('win','loss','draw')),
 owned AS (SELECT c.* FROM jjack_private.inventory i JOIN jjack_private.catalog c USING(item_id) WHERE i.account_id=p_account),
 sold AS (SELECT * FROM owned WHERE rarity IN ('일반','희귀','영웅','전설') AND price>0),
 series AS (SELECT g.*, s.hand_total,m.capacity,p.seat FROM g JOIN jjack_private.match_series_state s ON s.match_id=g.game_id JOIN jjack_private.matches m ON m.id=g.game_id JOIN jjack_private.match_players p ON p.match_id=g.game_id AND p.account_id=p_account WHERE g.series_final_points IS NOT NULL AND (SELECT count(*) FROM jjack_private.match_series_hands h WHERE h.match_id=g.game_id)=s.hand_total),
 hands AS (
 SELECT s.game_id,h.hand_no,s.finished_at,s.mode,s.assist,coalesce(w.r->>'kind','') IN ('ron','tsumo') AS won,case w.r->>'kind' when 'ron' then '론' when 'tsumo' then '쯔모' else null end AS win_type,coalesce((w.r->>'score')::int,0)+coalesce((w.r->>'dealer_bonus')::int,0) AS score,ARRAY(SELECT e->>0 FROM jsonb_array_elements(coalesce(w.r->'parts','[]'::jsonb)) e) AS parts,
 EXISTS(SELECT 1 FROM jjack_private.match_events e WHERE e.match_id=s.game_id AND e.seat=s.seat AND e.kind='chi' AND e.revision>=h.start_revision AND e.revision<=h.end_revision) AS chi,
 EXISTS(SELECT 1 FROM jjack_private.match_events e WHERE e.match_id=s.game_id AND e.seat=s.seat AND e.kind='pon' AND e.revision>=h.start_revision AND e.revision<=h.end_revision) AS pon
 FROM series s JOIN jjack_private.match_series_hands h ON h.match_id=s.game_id
 LEFT JOIN LATERAL (SELECT x.r FROM jsonb_array_elements(coalesce(h.result->'winners',jsonb_build_array(h.result))) x(r) WHERE x.r->>'kind' IN ('ron','tsumo') AND (x.r->>'winner')::int=s.seat LIMIT 1) w ON true WHERE NOT s.cpu_mixed
 UNION ALL
 SELECT g.game_id,1,g.finished_at,g.mode,g.assist,g.outcome='win',g.win_type,g.score+g.dealer_bonus,g.parts,g.chi>0,g.pon>0 FROM g WHERE NOT g.cpu_mixed AND g.series_final_points IS NULL
 ), runs AS (SELECT won,sum(CASE WHEN won THEN 0 ELSE 1 END) OVER(ORDER BY finished_at,game_id,hand_no) grp FROM hands),
 metrics AS (SELECT m.mission_id,m.target,CASE
 WHEN m.mission_id ~ '^play[0-9]+$' THEN (SELECT count(*) FROM g)
 WHEN m.mission_id ~ '^days[0-9]+$' THEN (SELECT count(DISTINCT (finished_at AT TIME ZONE 'Asia/Seoul')::date) FROM g)
 WHEN m.mission_id ~ '^fullround[0-9]+$' THEN (SELECT count(*) FROM series WHERE hand_total=capacity*4)
 WHEN m.mission_id='fiveplayer10' THEN (SELECT count(*) FROM g JOIN jjack_private.matches t ON t.id=g.game_id WHERE t.capacity=5 AND NOT g.cpu_mixed)
 WHEN m.mission_id='twoplayer20' THEN (SELECT count(*) FROM g JOIN jjack_private.matches t ON t.id=g.game_id WHERE t.capacity=2 AND NOT g.cpu_mixed)
 WHEN m.mission_id ~ '^matchwin[0-9]+$' THEN (SELECT count(*) FROM g WHERE outcome='win' AND NOT cpu_mixed)
 WHEN m.mission_id ~ '^fullwin[0-9]+$' THEN (SELECT count(*) FROM series WHERE outcome='win' AND NOT cpu_mixed AND hand_total=capacity*4)
 WHEN m.mission_id ~ '^win[0-9]+$' THEN (SELECT count(*) FROM hands WHERE won)
 WHEN m.mission_id ~ '^streak[0-9]+$' THEN (SELECT coalesce(max(n),0) FROM (SELECT count(*) n FROM runs WHERE won GROUP BY grp) x)
 WHEN m.mission_id ~ '^(론|쯔모)[0-9]+$' THEN (SELECT count(*) FROM hands WHERE won AND win_type=regexp_replace(m.mission_id,'[0-9]+$',''))
 WHEN m.mission_id='ron75' THEN (SELECT count(*) FROM hands WHERE won AND win_type='론')
 WHEN m.mission_id='tsumo75' THEN (SELECT count(*) FROM hands WHERE won AND win_type='쯔모')
 WHEN m.mission_id ~ '^(base|small|large)win[0-9]+$' THEN (SELECT count(*) FROM hands WHERE won AND mode=split_part(m.mission_id,'win',1))
 WHEN m.mission_id='allmodes' THEN (SELECT count(DISTINCT mode) FROM g)
 WHEN m.mission_id='allwins' THEN (SELECT count(DISTINCT mode) FROM hands WHERE won)
 WHEN m.mission_id='allwins20' THEN (SELECT coalesce(min(n),0) FROM (SELECT count(h.mode) n FROM (VALUES ('base'),('small'),('large')) v(mode) LEFT JOIN hands h ON h.mode=v.mode AND h.won GROUP BY v.mode) x)
 WHEN m.mission_id IN ('noassist','noassist25') THEN (SELECT count(*) FROM hands WHERE won AND NOT assist)
 WHEN m.mission_id ~ '^score[0-9]+$' THEN (SELECT coalesce(max(score),0) FROM hands WHERE won)
 WHEN m.mission_id LIKE 'yaku-%' THEN (SELECT count(*) FROM hands WHERE won AND (CASE m.mission_id WHEN 'yaku-tangyao10' THEN '탕야오' WHEN 'yaku-chanta10' THEN '찬타' WHEN 'yaku-straight10' THEN '스트레이트' WHEN 'yaku-iipeko10' THEN '이페코' WHEN 'yaku-chiitoitsu10' THEN '치또이츠' WHEN 'yaku-toitoi10' THEN '또이또이' WHEN 'yaku-sandai10' THEN '삼대자' WHEN 'yaku-allgreen5' THEN '올그린' ELSE substring(m.mission_id from 6) END)=ANY(parts))
 WHEN m.mission_id='chi' THEN (SELECT count(*) FROM hands WHERE chi)
 WHEN m.mission_id='pon' THEN (SELECT count(*) FROM hands WHERE pon)
 WHEN m.mission_id IN ('owned25','owned30') THEN (SELECT count(*) FROM sold)
 WHEN m.mission_id ~ '^owned[0-9]+$' THEN (SELECT count(*) FROM owned)
 WHEN m.mission_id LIKE 'slot-%' THEN (SELECT count(*) FROM owned WHERE slot=substring(m.mission_id from 6))
 WHEN m.mission_id IN ('hat5','acc5','bg5') THEN (SELECT count(*) FROM sold WHERE slot=left(m.mission_id,-1))
 WHEN m.mission_id='allslots3' THEN (SELECT coalesce(min(n),0) FROM (SELECT count(s.slot) n FROM (VALUES ('hat'),('acc'),('clothes'),('bg'),('eyes'),('color')) v(slot) LEFT JOIN sold s ON s.slot=v.slot GROUP BY v.slot) x)
 WHEN m.mission_id='allslots' THEN (SELECT count(DISTINCT slot) FROM owned)
 WHEN m.mission_id IN ('look4','look6') THEN coalesce((SELECT peak FROM jjack_private.look_peak WHERE account_id=p_account),0)
 WHEN m.mission_id IN ('rare1','rare3') THEN (SELECT count(*) FROM owned WHERE rarity IN ('희귀','영웅','전설'))
 WHEN m.mission_id='rare8' THEN (SELECT count(*) FROM sold WHERE rarity IN ('희귀','영웅','전설'))
 WHEN m.mission_id='limited3' THEN (SELECT count(*) FROM sold WHERE rarity IN ('영웅','전설'))
 WHEN m.mission_id='legend' THEN (SELECT count(*) FROM owned WHERE rarity='전설')
 ELSE 0 END AS progress FROM jjack_private.mission_catalog m)
 INSERT INTO jjack_private.mission_progress(account_id,mission_id,progress,completed_at)
 SELECT p_account,mission_id,progress,CASE WHEN progress>=target THEN now() ELSE NULL END FROM metrics
 ON CONFLICT(account_id,mission_id) DO UPDATE SET progress=greatest(jjack_private.mission_progress.progress,excluded.progress),completed_at=coalesce(jjack_private.mission_progress.completed_at,excluded.completed_at);
 PERFORM jjack_private.grant_special_achievements(p_account);
END $function$;

CREATE OR REPLACE FUNCTION jjack_private.special_publish_grant()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 if new.item_id in ('newbie_sparrow_badge','elder_sparrow_staff','rainbow_crystal_wings','sparrow_doctor_cap','sacred_tree_legendary_forest') and new.published is not null and old.published is null then
 perform jjack_private.grant_special_achievements(a.id) from jjack_private.accounts a where a.status='approved';
 end if; return new;
end $function$;

CREATE OR REPLACE FUNCTION public.jjack_economy_portal(p_action text, p_token text, p_item text DEFAULT NULL::text, p_slot text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare aid uuid; data jsonb;
begin
 if not exists(select 1 from jjack_private.rollout where singleton and member_access) then return jsonb_build_object('ok',false,'code','closed'); end if;
 aid:=jjack_private.session_account(p_token);
 if aid is null then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
 case p_action
 when 'catalog' then
 perform jjack_private.grant_special_achievements(aid);
 select coalesce(jsonb_agg(jsonb_build_object('id',c.item_id,'name',c.name,'slot',c.slot,'cost',c.price,'rarity',c.rarity,'available',c.approved and c.rarity in ('일반','희귀'),'special',c.rarity='특별','honor',EXISTS(SELECT 1 FROM jjack_private.honor_item_rules hr WHERE hr.item_id=c.item_id),'honor_rules',coalesce((select jsonb_agg(jsonb_build_object('period',hr.period,'category',hr.category) order by hr.period,hr.category) from jjack_private.honor_item_rules hr where hr.item_id=c.item_id and hr.enabled and hr.approved_art_hash=jjack_private.honor_art_hash(c.item_id)),'[]'::jsonb),'condition',s.condition_text,'target',s.target,'progress',s.progress) order by c.slot,c.price,c.item_id),'[]'::jsonb) into data from jjack_private.catalog c left join jjack_private.special_achievement_status(aid) s on s.item_id=c.item_id where (c.approved and c.rarity in ('일반','희귀')) or (c.rarity='특별' and exists(select 1 from jjack_private.item_art a where a.item_id=c.item_id and a.published is not null) and (NOT EXISTS(SELECT 1 FROM jjack_private.honor_item_rules hr WHERE hr.item_id=c.item_id) OR EXISTS(SELECT 1 FROM jjack_private.honor_item_rules hr WHERE hr.item_id=c.item_id AND hr.enabled AND hr.approved_art_hash=jjack_private.honor_art_hash(c.item_id)))) or jjack_private.honor_has_wear_right(aid,c.item_id) or exists(select 1 from jjack_private.inventory i where i.account_id=aid and i.item_id=c.item_id);
 return jjack_private.economy_snapshot(aid)||jsonb_build_object('items',data);
 when 'buy' then return jjack_private.purchase_normal_quoted(aid,p_item,p_slot::integer);
 when 'equip' then return jjack_private.set_equipped(aid,p_slot,p_item);
 else return jsonb_build_object('ok',false,'code','invalid');
 end case;
end; $function$;

-- Recalculate existing verified mission history once; no currency or existing item removals.
DO $backfill$ BEGIN PERFORM jjack_private.refresh_missions(a.id) FROM jjack_private.accounts a WHERE jjack_private.account_eligible(a.id) AND NOT jjack_private.cpu_is_agent(a.id); END $backfill$;
