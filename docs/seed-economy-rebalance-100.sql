-- Approved 100-mission rebalance. Apply once, transactionally; do not run while a game is active.
LOCK TABLE jjack_private.matches,jjack_private.wallets,jjack_private.mission_progress,jjack_private.mission_catalog IN SHARE ROW EXCLUSIVE MODE;
DO $guard$ BEGIN IF EXISTS(SELECT 1 FROM jjack_private.matches WHERE rewards_settled_at IS NULL AND phase NOT IN ('ended','cancelled')) THEN RAISE EXCEPTION 'Active match: defer migration'; END IF; IF (SELECT count(*) FROM jjack_private.mission_catalog)<>65 OR (SELECT sum(reward) FROM jjack_private.mission_catalog)<>15725 THEN RAISE EXCEPTION 'Unexpected catalog'; END IF; END $guard$;
ALTER TABLE jjack_private.mission_progress ADD COLUMN protected_reward integer CHECK(protected_reward>0);
-- Materialize any already eligible old milestones before changing rules.
DO $old$ DECLARE a record; BEGIN FOR a IN SELECT account_id FROM jjack_private.wallets WHERE jjack_private.account_eligible(account_id) LOOP PERFORM jjack_private.refresh_missions(a.account_id); END LOOP; END $old$;
UPDATE jjack_private.mission_progress p SET protected_reward=m.reward FROM jjack_private.mission_catalog m WHERE p.mission_id=m.mission_id AND p.completed_at IS NOT NULL AND p.claimed_at IS NULL;
UPDATE jjack_private.mission_catalog m SET target=v.target,reward=v.reward,description=v.description FROM (VALUES ('play1',1,30,'온라인 대전 1회 정상 완료'),
('play5',5,50,'온라인 대전 5회 정상 완료'),
('play10',10,80,'온라인 대전 10회 정상 완료'),
('play30',40,120,'온라인 대전 40회 정상 완료'),
('play50',75,180,'온라인 대전 75회 정상 완료'),
('play100',150,350,'온라인 대전 150회 정상 완료'),
('play300',300,700,'온라인 대전 300회 정상 완료'),
('allmodes',3,100,'세 가지 룰에서 각각 온라인 대전 정상 완주'),
('win1',1,40,'화료 1회'),
('win5',10,70,'화료 10회'),
('win10',25,120,'화료 25회'),
('win30',60,200,'화료 60회'),
('win50',120,300,'화료 120회'),
('win100',250,600,'화료 250회'),
('streak3',3,100,'3연속 화료'),
('streak5',5,200,'5연속 화료'),
('streak10',10,500,'10연속 화료'),
('론1',1,25,'론 화료 1회'),
('론10',10,100,'론 화료 10회'),
('론30',30,200,'론 화료 30회'),
('쯔모1',1,25,'쯔모 화료 1회'),
('쯔모10',10,100,'쯔모 화료 10회'),
('쯔모30',30,200,'쯔모 화료 30회'),
('basewin1',1,25,'기본 룰 화료 1회'),
('basewin10',20,120,'기본 룰 화료 20회'),
('smallwin1',1,25,'2~3인 변형룰 화료 1회'),
('smallwin10',20,120,'2~3인 변형룰 화료 20회'),
('largewin1',1,25,'4~5인 변형룰 화료 1회'),
('largewin10',20,120,'4~5인 변형룰 화료 20회'),
('allwins',3,180,'세 가지 룰에서 각각 화료'),
('noassist',5,80,'화료 도우미 OFF로 5국 화료'),
('score10',10,60,'한 국 화료 점수 10점 이상'),
('score20',20,150,'한 국 화료 점수 20점 이상'),
('score30',30,350,'한 국 화료 점수 30점 이상'),
('yaku-탕야오',3,40,'탕야오가 포함된 화료 3회'),
('yaku-찬타',3,60,'찬타가 포함된 화료 3회'),
('yaku-스트레이트',2,100,'스트레이트가 포함된 화료 2회'),
('yaku-이페코',2,100,'이페코가 포함된 화료 2회'),
('yaku-치또이츠',2,120,'치또이츠가 포함된 화료 2회'),
('yaku-또이또이',2,70,'또이또이가 포함된 화료 2회'),
('yaku-삼대자',2,120,'삼대자가 포함된 화료 2회'),
('yaku-올그린',1,250,'올그린가 포함된 화료 1회'),
('yaku-칭야오',1,300,'칭야오가 포함된 화료 1회'),
('yaku-슈퍼레드',1,450,'슈퍼레드가 포함된 화료 1회'),
('yaku-양캉즈',1,550,'양캉즈가 포함된 화료 1회'),
('chi',3,25,'치 선언이 확정된 국 3회 (대전 정상 완주)'),
('pon',3,25,'퐁 선언이 확정된 국 3회 (대전 정상 완주)'),
('owned1',1,20,'아이템 1종 보유'),
('owned3',3,35,'아이템 3종 보유'),
('owned5',5,50,'아이템 5종 보유'),
('owned10',10,100,'아이템 10종 보유'),
('owned15',15,160,'아이템 15종 보유'),
('owned20',20,250,'아이템 20종 보유'),
('slot-hat',2,10,'모자 아이템 2종 보유'),
('slot-acc',2,10,'액세서리 아이템 2종 보유'),
('slot-clothes',2,10,'옷 아이템 2종 보유'),
('slot-bg',2,10,'배경 아이템 2종 보유'),
('slot-eyes',2,10,'눈 모양 아이템 2종 보유'),
('slot-color',2,10,'참새 색상 아이템 2종 보유'),
('allslots',6,100,'6개 꾸미기 부위 아이템 보유'),
('look4',4,40,'4개 부위 동시에 착용'),
('look6',6,120,'6개 부위 동시에 착용'),
('rare1',1,60,'희귀 이상 아이템 1종 보유'),
('rare3',3,120,'희귀 이상 아이템 3종 보유'),
('legend',1,200,'전설 아이템 1종 보유')) v(id,target,reward,description) WHERE m.mission_id=v.id;
INSERT INTO jjack_private.mission_catalog(mission_id,category,name,description,target,reward,secret,sort_order) VALUES ('days7','play','일주일의 발자국','정상 온라인 대전 완주 날짜 누적 7일',7,10,false,66),
('days30','play','한 달의 발자국','정상 온라인 대전 완주 날짜 누적 30일',30,20,false,67),
('days90','play','계절을 함께한 참새','정상 온라인 대전 완주 날짜 누적 90일',90,30,false,68),
('days180','play','반년의 둥지','정상 온라인 대전 완주 날짜 누적 180일',180,50,false,69),
('fullround10','play','끝까지 짹짹','4바퀴 대전 10회 완주',10,10,false,70),
('fullround50','play','긴 호흡의 달인','4바퀴 대전 50회 완주',50,25,false,71),
('fiveplayer10','play','북적이는 둥지','실제 사람 5인 대전 10회 완주',10,10,false,72),
('twoplayer20','play','둘이서 짹짹','실제 사람 2인 대전 20회 완주',20,10,false,73),
('play500','play','광장의 산증인','온라인 500회 완주',500,50,false,74),
('play1000','play','천 번의 날갯짓','온라인 1000회 완주',1000,75,false,75),
('matchwin10','win','승리의 둥지','전체 온라인 대전 최종 우승 10회',10,10,false,76),
('matchwin30','win','광장의 승부사','전체 온라인 대전 최종 우승 30회',30,20,false,77),
('matchwin100','win','숲속의 챔피언','전체 온라인 대전 최종 우승 100회',100,40,false,78),
('fullwin10','win','마지막까지 강한 참새','4바퀴 최종 우승 10회',10,10,false,79),
('fullwin50','win','장기전의 제왕','4바퀴 최종 우승 50회',50,30,false,80),
('ron75','win','매의 눈 마스터','론 화료 75국',75,15,false,81),
('tsumo75','win','행운의 날개 마스터','쯔모 화료 75국',75,15,false,82),
('noassist25','win','혼자서도 척척','도우미 OFF 화료 25국',25,15,false,83),
('allwins20','win','세 둥지의 달인','세 룰 각각 화료 20국',20,25,false,84),
('yaku-tangyao10','yaku','숫자 정리의 달인','탕야오 화료 10국',10,10,false,85),
('yaku-chanta10','yaku','끝자리 전문가','찬타 화료 10국',10,10,false,86),
('yaku-straight10','yaku','한 줄의 장인','스트레이트 화료 10국',10,10,false,87),
('yaku-iipeko10','yaku','쌍둥이 무늬','이페코 화료 10국',10,10,false,88),
('yaku-chiitoitsu10','yaku','짝꿍 모으기 달인','치또이츠 화료 10국',10,10,false,89),
('yaku-toitoi10','yaku','삼총사 장인','또이또이 화료 10국',10,10,false,90),
('yaku-sandai10','yaku','세 쌍의 달인','삼대자 화료 10국',10,10,false,91),
('yaku-allgreen5','yaku','초록 숲의 주인','올그린 화료 5국',5,25,false,92),
('hat5','dress','모자장이 참새','판매 상품 모자 5종 보유',5,10,false,93),
('acc5','dress','작은 보석함','판매 상품 액세서리 5종 보유',5,10,false,94),
('bg5','dress','풍경 수집가','판매 상품 배경 5종 보유',5,10,false,95),
('allslots3','dress','골고루 모았어요','6부위마다 판매 상품 3종 이상 보유',3,20,false,96),
('owned25','dress','옷장 하나 더','판매 상품 25종 보유',25,15,false,97),
('owned30','dress','방앗간 명예 단골','판매 상품 30종 보유',30,25,false,98),
('rare8','dress','반짝이는 옷장','희귀 이상 판매 상품 8종 보유',8,20,false,99),
('limited3','dress','한정판 보물상자','영웅·전설 판매 상품 3종 보유',3,30,false,100);
CREATE OR REPLACE FUNCTION jjack_private.refresh_missions(p_account uuid)
RETURNS void LANGUAGE plpgsql SET search_path TO '' AS $function$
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
END $function$;
CREATE OR REPLACE FUNCTION jjack_private.claim_verified_mission(p_account uuid, p_mission text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare amount integer; p jjack_private.mission_progress%rowtype;
begin
 if not jjack_private.account_eligible(p_account) then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
 perform 1 from jjack_private.wallets where account_id=p_account for update;
 if not found then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
 perform jjack_private.refresh_missions(p_account);
 select * into p from jjack_private.mission_progress where account_id=p_account and mission_id=p_mission for update;
 if not found or p.completed_at is null then return jsonb_build_object('ok',false,'code','not_ready'); end if;
 if p.claimed_at is not null then return jjack_private.records_snapshot(p_account)||jsonb_build_object('already_claimed',true); end if;
 select coalesce(p.protected_reward,reward) into strict amount from jjack_private.mission_catalog where mission_id=p_mission;
 insert into jjack_private.seed_ledger(account_id,event_key,amount,reason) values(p_account,'mission:'||p_mission,amount,'참새 도감 보상');
 update jjack_private.wallets set balance=balance+amount,updated_at=now() where account_id=p_account;
 update jjack_private.mission_progress set claimed_at=now() where account_id=p_account and mission_id=p_mission;
 return jjack_private.records_snapshot(p_account)||jsonb_build_object('awarded',amount);
end $function$
;
CREATE OR REPLACE FUNCTION jjack_private.records_snapshot(p_account uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare missions jsonb; stats jsonb; history jsonb;
begin
 perform jjack_private.refresh_missions(p_account);
 select coalesce(jsonb_agg(case when m.secret and p.completed_at is null then jsonb_build_object('id','hidden-'||m.sort_order,'secret',true,'category',m.category,'name','숨겨진 도감','description','조건을 달성하면 공개돼요.','target',null,'progress',null,'reward',null,'completed',false,'claimed',false) else jsonb_build_object('id',m.mission_id,'category',m.category,'name',m.name,'description',m.description,'target',m.target,'progress',case when p.completed_at is not null then greatest(p.progress,m.target) else p.progress end,'reward',coalesce(p.protected_reward,m.reward),'secret',m.secret,'completed',p.completed_at is not null,'claimed',p.claimed_at is not null) end order by m.sort_order),'[]'::jsonb) into missions
 from jjack_private.mission_catalog m join jjack_private.mission_progress p using(mission_id) where p.account_id=p_account;
 select coalesce(jsonb_object_agg(kind,summary),'{}'::jsonb) into stats from (select k.kind,jsonb_build_object('games',count(g.game_id),'wins',count(*) filter(where g.outcome='win'),'losses',count(*) filter(where g.outcome='loss'),'draws',count(*) filter(where g.outcome='draw'),'best',coalesce(max(g.score+g.dealer_bonus),0),'earned',coalesce(sum(g.reward),0)) summary from (values('practice'),('online')) k(kind) left join jjack_private.game_results g on g.account_id=p_account and g.kind=k.kind group by k.kind) s;
 select coalesce(jsonb_agg(to_jsonb(h) order by h.finished_at desc,h.game_id desc),'[]'::jsonb) into history from (select game_id,kind,mode,outcome,win_type,score,dealer_bonus,assist,parts,reward,finished_at,series_final_points,cpu_mixed from jjack_private.game_results where account_id=p_account order by finished_at desc,game_id desc limit 30) h;
 return jjack_private.economy_snapshot(p_account)||jsonb_build_object('missions',missions,'stats',stats,'history',history);
end $function$
;
CREATE OR REPLACE FUNCTION jjack_private.record_series_result(p_game uuid, p_account uuid, p_kind text, p_mode text, p_outcome text, p_type text, p_score integer, p_dealer integer, p_assist boolean, p_parts text[], p_chi integer, p_pon integer, p_final_points integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg jjack_private.reward_settings%rowtype; total integer:=0; earned integer:=0; tier integer:=0; today date:=(now() at time zone 'Asia/Seoul')::date; prior jjack_private.game_results%rowtype; cpu_pct int; mixed boolean; hand_count int; rotation_count int;
begin
 select reward_percent into cpu_pct from jjack_private.match_cpu_config where match_id=p_game;
 mixed:=cpu_pct is not null;
 if jjack_private.cpu_is_agent(p_account) then raise exception 'CPU reward prohibited';end if;
 if p_kind<>'online' or p_final_points is null or p_final_points<0 then raise exception 'Invalid series result';end if;
 if not jjack_private.account_eligible(p_account) then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
 perform 1 from jjack_private.wallets where account_id=p_account for update;
 if not found then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
 select * into prior from jjack_private.game_results where game_id=p_game and account_id=p_account;
 if found then return jsonb_build_object('ok',true,'reward',prior.reward,'duplicate',true); end if;
 select * into strict cfg from jjack_private.reward_settings where singleton;
 if p_kind='practice' and p_outcome='win' then
 select coalesce(sum(reward),0) into earned from jjack_private.game_results where account_id=p_account and kind='practice' and reward_day=today;
 total:=least(cfg.practice_win,greatest(0,cfg.practice_daily_cap-earned));
 elsif p_kind='online' then
 select s.hand_total,s.hand_total/m.capacity into strict hand_count,rotation_count from jjack_private.match_series_state s join jjack_private.matches m on m.id=s.match_id where s.match_id=p_game;
 total:=case when cfg.online_completion=0 then 0 else greatest(0,cfg.online_completion-10+hand_count) end;
 if total>0 and not jjack_private.repeat_completion_allowed(p_game) then
 insert into jjack_private.admin_audit(actor_id,account_id,action,detail) values('00000000-0000-0000-0000-000000000000'::uuid,p_account,'economy_repeat_guard',jsonb_build_object('actor_type','system_rule','match_id',p_game,'before',total,'after',0,'rule','same_roster_5_prior_under_45s_in_10m'));
 total:=0;
 end if;
 if p_outcome='win' then
 select seeds into tier from jjack_private.reward_tiers where min_score<=p_score and p_score>0 order by min_score desc limit 1;
 total:=total+coalesce(tier,0)*case rotation_count when 1 then 50 when 2 then 70 when 3 then 85 else 100 end/100;
 if not mixed and not exists(select 1 from jjack_private.game_results where account_id=p_account and kind='online' and outcome='win' and reward_day=today and not cpu_mixed) then total:=total+cfg.daily_first_win; end if;
 end if;
 end if;
 if mixed then total:=total*cpu_pct/100;end if;
 insert into jjack_private.game_results(game_id,account_id,kind,mode,outcome,win_type,score,dealer_bonus,assist,parts,chi,pon,reward_day,reward,series_final_points,cpu_mixed) values(p_game,p_account,p_kind,p_mode,p_outcome,p_type,p_score,p_dealer,p_assist,coalesce(p_parts,'{}'),p_chi,p_pon,today,total,p_final_points,mixed);
 if total>0 then
 insert into jjack_private.seed_ledger(account_id,event_key,amount,reason) values(p_account,'game:'||p_game::text,total,'검증된 게임 보상');
 update jjack_private.wallets set balance=balance+total,updated_at=now() where account_id=p_account;
 end if;
 return jsonb_build_object('ok',true,'reward',total);
end $function$
;
UPDATE jjack_private.reward_settings SET online_completion=15,daily_first_win=30,practice_win=0,practice_daily_cap=0 WHERE singleton;
UPDATE jjack_private.reward_tiers t SET seeds=v.seeds FROM (VALUES (5,30),(7,40),(10,50),(15,80),(20,120),(30,180)) v(min_score,seeds) WHERE t.min_score=v.min_score;
INSERT INTO jjack_private.admin_audit(actor_id,action,detail) VALUES('00000000-0000-0000-0000-000000000000'::uuid,'economy_policy_migration',jsonb_build_object('actor_type','system_migration','policy','2026-12-15_100_missions','before_total',15725,'after_total',9875,'online_completion',15,'daily_first_win',30));
DO $check$ DECLARE a record; n integer; BEGIN
 IF (SELECT count(*) FROM jjack_private.mission_catalog)<>100 OR (SELECT sum(reward) FROM jjack_private.mission_catalog)<>9875 THEN RAISE EXCEPTION 'Catalog checksum failed'; END IF;
 FOR a IN SELECT account_id FROM jjack_private.wallets WHERE jjack_private.account_eligible(account_id) LOOP
 PERFORM jjack_private.refresh_missions(a.account_id);
 SELECT count(*) INTO n FROM jjack_private.mission_progress WHERE account_id=a.account_id; IF n<>100 THEN RAISE EXCEPTION 'Progress count mismatch'; END IF;
 END LOOP;
END $check$;
