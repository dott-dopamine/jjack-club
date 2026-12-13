-- Guarded series routing. New matches only; rollout disabled initially.
create table jjack_private.series_rollout(singleton boolean primary key default true check(singleton), enabled boolean not null default false);
insert into jjack_private.series_rollout(singleton,enabled) values(true,false);
alter table jjack_private.series_rollout enable row level security;
revoke all on jjack_private.series_rollout from public,anon,authenticated;
alter table jjack_private.game_results add column series_final_points integer check(series_final_points>=0);
alter table jjack_private.game_results drop constraint game_results_check,
 add constraint game_results_check check (
 (outcome='win' and ((win_type is not null and score>0) or (series_final_points is not null and win_type is null and score=0 and dealer_bonus=0)))
 or (outcome<>'win' and win_type is null and score=0 and dealer_bonus=0));
create function jjack_private.series_is_intermission(p_match uuid) returns boolean language sql stable set search_path='' as $fn$
 select exists(select 1 from jjack_private.match_series_state s join jjack_private.matches g on g.id=s.match_id where g.id=p_match and g.phase='ended' and g.result->>'kind' in ('draw','ron','tsumo') and s.hand_no<s.hand_total and g.rewards_settled_at is null)
$fn$;
create function jjack_private.series_snapshot_info(p_account uuid,p_match uuid) returns jsonb language sql stable set search_path='' as $fn$
 select jsonb_build_object('hand_no',s.hand_no,'hand_total',s.hand_total,'round',1+(s.hand_no-1)/g.capacity,'dealer',s.dealer_seat,'intermission',jjack_private.series_is_intermission(g.id),'ready',(select count(*) from jjack_private.match_series_ready r where r.match_id=g.id and r.hand_no=s.hand_no),'self_ready',exists(select 1 from jjack_private.match_series_ready r where r.match_id=g.id and r.hand_no=s.hand_no and r.seat=own.seat),'finished',s.hand_no=s.hand_total and g.rewards_settled_at is not null,'standings',(select jsonb_agg(jsonb_build_object('seat',p.seat,'points',p.points,'rank',p.rk) order by p.rk,p.seat) from (select seat,points,dense_rank() over(order by points desc) rk from jjack_private.match_players where match_id=g.id) p))
 from jjack_private.match_series_state s join jjack_private.matches g on g.id=s.match_id join jjack_private.match_players own on own.match_id=g.id and own.account_id=p_account where g.id=p_match
$fn$;
CREATE OR REPLACE FUNCTION jjack_private.record_series_result(p_game uuid, p_account uuid, p_kind text, p_mode text, p_outcome text, p_type text, p_score integer, p_dealer integer, p_assist boolean, p_parts text[], p_chi integer, p_pon integer, p_final_points integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg jjack_private.reward_settings%rowtype; total integer:=0; earned integer:=0; tier integer:=0; today date:=(now() at time zone 'Asia/Seoul')::date; prior jjack_private.game_results%rowtype;
begin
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
 total:=cfg.online_completion;
 if total>0 and not jjack_private.repeat_completion_allowed(p_game) then
 insert into jjack_private.admin_audit(actor_id,account_id,action,detail) values('00000000-0000-0000-0000-000000000000'::uuid,p_account,'economy_repeat_guard',jsonb_build_object('actor_type','system_rule','match_id',p_game,'before',total,'after',0,'rule','same_roster_5_prior_under_45s_in_10m'));
 total:=0;
 end if;
 if p_outcome='win' then
 select seeds into tier from jjack_private.reward_tiers where min_score<=p_score and p_score>0 order by min_score desc limit 1;
 total:=total+coalesce(tier,0);
 if not exists(select 1 from jjack_private.game_results where account_id=p_account and kind='online' and outcome='win' and reward_day=today) then total:=total+cfg.daily_first_win; end if;
 end if;
 end if;
 insert into jjack_private.game_results(game_id,account_id,kind,mode,outcome,win_type,score,dealer_bonus,assist,parts,chi,pon,reward_day,reward,series_final_points) values(p_game,p_account,p_kind,p_mode,p_outcome,p_type,p_score,p_dealer,p_assist,coalesce(p_parts,'{}'),p_chi,p_pon,today,total,p_final_points);
 if total>0 then
 insert into jjack_private.seed_ledger(account_id,event_key,amount,reason) values(p_account,'game:'||p_game::text,total,'검증된 게임 보상');
 update jjack_private.wallets set balance=balance+total,updated_at=now() where account_id=p_account;
 end if;
 return jsonb_build_object('ok',true,'reward',total);
end $function$;
create function jjack_private.series_settle(p_match uuid) returns void language plpgsql set search_path='' as $fn$
declare g jjack_private.matches%rowtype; st jjack_private.match_series_state%rowtype; p record; best jsonb; raw int; bonus int; labels text[]; wtype text; outcome text; maxp int; minp int; chi_count int; pon_count int; r jsonb;
begin
 select * into strict g from jjack_private.matches where id=p_match for update;
 if g.rewards_settled_at is not null then return;end if;
 select * into strict st from jjack_private.match_series_state where match_id=p_match;
 if g.phase<>'ended' or st.hand_no<>st.hand_total or g.result->>'kind' not in ('draw','ron','tsumo') or (select count(*) from jjack_private.match_series_hands where match_id=p_match)<>st.hand_total then raise exception 'Series not complete';end if;
 if (select count(*) from jjack_private.match_players where match_id=p_match)<>g.capacity then raise exception 'Incomplete series roster';end if;
 select max(points),min(points) into maxp,minp from jjack_private.match_players where match_id=p_match;
 for p in select account_id,seat,points from jjack_private.match_players where match_id=p_match order by account_id loop
  if not jjack_private.account_eligible(p.account_id) then continue;end if;
  outcome:=case when maxp=minp then 'draw' when p.points=maxp then 'win' else 'loss' end;
  best:=null; raw:=0; bonus:=0; wtype:=null; labels:='{}';
  if outcome='win' then
   select h.result into best from jjack_private.match_series_hands h where h.match_id=p_match and h.result->>'kind' in ('ron','tsumo') and (h.result->>'winner')::int=p.seat order by (h.result->>'score')::int desc,(h.result->>'dealer_bonus')::int desc,h.hand_no limit 1;
   if best is not null then raw:=(best->>'score')::int;bonus:=(best->>'dealer_bonus')::int;wtype:=case when best->>'kind'='ron' then '론' else '쯔모' end;select coalesce(array_agg(x->>0),'{}'::text[]) into labels from jsonb_array_elements(best->'parts') x;end if;
  end if;
  select count(*) filter(where kind='chi'),count(*) filter(where kind='pon') into chi_count,pon_count from jjack_private.match_events where match_id=p_match and seat=p.seat;
  r:=jjack_private.record_series_result(p_match,p.account_id,'online',g.mode,outcome,wtype,raw,bonus,g.assist,labels,chi_count,pon_count,p.points);
  if r->>'ok' is distinct from 'true' then raise exception 'Series reward write failed';end if;
  perform jjack_private.refresh_missions(p.account_id);
 end loop;
 update jjack_private.matches set rewards_settled_at=now() where id=p_match;
end $fn$;
revoke execute on function jjack_private.series_is_intermission(uuid),jjack_private.series_snapshot_info(uuid,uuid),jjack_private.series_settle(uuid),jjack_private.record_series_result(uuid,uuid,text,text,text,text,integer,integer,boolean,text[],integer,integer,integer) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION jjack_private.match_finish_rules_dev(p_match uuid, p_seat integer, p_kind text, p_score jsonb, p_loser integer DEFAULT NULL::integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare g jjack_private.matches%rowtype; dealer int; bonus int; raw int; finalpoints int; pay int; amount int; received int:=0; p record; winhand int[]; opened int[];
begin
 if exists(select 1 from jjack_private.match_series_state where match_id=p_match) then perform jjack_private.series_finish_rules(p_match,p_seat,p_kind,p_score,p_loser);return;end if;
 select * into strict g from jjack_private.matches where id=p_match for update;
 if g.phase='ended' then raise exception 'Match already ended';end if;
 select seat into strict dealer from jjack_private.match_events where match_id=p_match and revision=0;
 raw:=(p_score->>'points')::int;
 if p_score->>'valid' is distinct from 'true' or raw is null then raise exception 'Invalid score';end if;
 bonus:=case when p_seat=dealer then 2 else 0 end;finalpoints:=raw+bonus;
 if p_kind='ron' then
 select least(points,finalpoints) into strict amount from jjack_private.match_players where match_id=p_match and seat=p_loser;
 update jjack_private.match_players set points=points-amount where match_id=p_match and seat=p_loser;
 received:=amount;
 elsif p_kind='tsumo' then
 pay:=(finalpoints+g.capacity-2)/(g.capacity-1);
 for p in select seat,points from jjack_private.match_players where match_id=p_match and seat<>p_seat loop
 amount:=least(p.points,pay);
 update jjack_private.match_players set points=points-amount where match_id=p_match and seat=p.seat;
 received:=received+amount;
 end loop;
 else raise exception 'Invalid win type';end if;
 update jjack_private.match_players set points=points+received where match_id=p_match and seat=p_seat;
 select hand,open_tiles into strict winhand,opened from jjack_private.match_players where match_id=p_match and seat=p_seat;
 if p_kind='ron' then winhand:=array_append(winhand,g.last_tile);end if;
 update jjack_private.matches set phase='ended',result=jsonb_build_object('winner',p_seat,'kind',p_kind,'score',raw,'dealer_bonus',bonus,'points',finalpoints,'received',received,'parts',p_score->'parts','winning_hand',jjack_private.tiles_json(winhand),'open',jjack_private.tiles_json(opened)),drawn=null,last_tile=null,passed='{}',updated_at=now() where id=p_match;
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.match_win_score(p_match uuid, p_account uuid, p_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare g jjack_private.matches%rowtype; own jjack_private.match_players%rowtype; s jsonb;
begin
 if exists(select 1 from jjack_private.match_series_state where match_id=p_match) then return jjack_private.series_win_score(p_match,p_account,p_type);end if;
 select * into g from jjack_private.matches where id=p_match;
 if not found then return null;end if;
 select * into own from jjack_private.match_players where match_id=p_match and account_id=p_account;
 if not found or own.win_locked then return null;end if;
 if p_type='tsumo' then
 if g.phase<>'discard' or g.turn_seat<>own.seat or g.drawn is null then return null;end if;
 s:=jjack_private.score_hand(own.hand,g.mode,g.dora/4,own.open_tiles);
 elsif p_type='ron' then
 if g.phase<>'response' or g.turn_seat=own.seat or own.seat=any(g.passed) or g.last_tile is null then return null;end if;
 if exists(select 1 from jjack_private.match_events where match_id=p_match and kind='discard' and seat=own.seat and tile/4=g.last_tile/4) then return null;end if;
 s:=jjack_private.score_hand(array_append(own.hand,g.last_tile),g.mode,g.dora/4,own.open_tiles);
 else return null;end if;
 if s->>'valid'='true' then return s;end if;
 return null;
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.match_rules_snapshot(p_account uuid, p_match uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare snap jsonb; g jjack_private.matches%rowtype; own jjack_private.match_players%rowtype; ron jsonb; tsumo jsonb; canron boolean; cantsumo boolean; pl jsonb; controls jsonb;
begin
 snap:=jjack_private.match_snapshot(p_account,p_match);
 if snap->>'ok' is distinct from 'true' then return snap;end if;
 select * into strict g from jjack_private.matches where id=p_match;
 select * into strict own from jjack_private.match_players where match_id=p_match and account_id=p_account;
 canron:=not own.win_locked and g.phase='response' and g.turn_seat<>own.seat and not own.seat=any(g.passed);
 cantsumo:=not own.win_locked and g.phase='discard' and g.turn_seat=own.seat and g.drawn is not null;
 -- Auto-pass and the response controls must use the same eligibility check.
 -- Assist OFF still hides score details and retains manual tsumo judgement.
 if canron then ron:=jjack_private.match_win_score(p_match,p_account,'ron');end if;
 canron:=ron is not null;
 if g.assist then
 if cantsumo then tsumo:=jjack_private.match_win_score(p_match,p_account,'tsumo');end if;
 cantsumo:=tsumo is not null;
 end if;
 controls:=jsonb_build_object('can_ron',canron,'can_tsumo',cantsumo,'win_locked',own.win_locked,'claims',jjack_private.match_claim_options(p_match,p_account));
 if g.assist then controls:=controls||jsonb_build_object('ron_score',ron,'tsumo_score',tsumo);end if;
 select jsonb_agg(x||jsonb_build_object('open',jjack_private.tiles_json(p.open_tiles)) order by p.seat) into pl from jsonb_array_elements(snap->'match'->'players') x join jjack_private.match_players p on p.match_id=p_match and p.seat=(x->>'seat')::integer;
 return jsonb_set(snap,'{match}',(snap->'match')||jsonb_build_object('players',pl,'controls',controls,'result',g.result)||case when exists(select 1 from jjack_private.match_series_state where match_id=p_match) then jsonb_build_object('series',jjack_private.series_snapshot_info(p_account,p_match)) else '{}'::jsonb end);
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.online_room_action(p_account uuid, p_action text, p_room uuid DEFAULT NULL::uuid, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare mid uuid; outdata jsonb; enabled boolean;
begin
 if not jjack_private.account_eligible(p_account) then return jsonb_build_object('ok',false,'code','session_invalid');end if;
 perform pg_advisory_xact_lock(713501,91);
 select match_access into strict enabled from jjack_private.rollout where singleton;
 mid:=jjack_private.pending_match(p_account);
 if mid is not null then
  if not enabled then return jsonb_build_object('ok',false,'code','match_closed');end if;
  if p_action in ('list','start') then return jjack_private.match_rules_snapshot(p_account,mid);end if;
  return jsonb_build_object('ok',false,'code','active_match');
 end if;
 if p_action<>'start' then return jjack_private.room_action(p_account,p_action,p_room,p_data);end if;
 if not enabled then return jjack_private.room_action(p_account,p_action,p_room,p_data);end if;
 if exists(select 1 from jjack_private.room_seats s where s.room_id=p_room and jjack_private.pending_match(s.account_id) is not null) then return jsonb_build_object('ok',false,'code','active_match');end if;
 outdata:=jjack_private.match_start_dev(p_account,p_room);
 if outdata->>'ok' is distinct from 'true' then return outdata;end if;
 mid:=(outdata->'match'->>'id')::uuid;
 if exists(select 1 from jjack_private.series_rollout sr where sr.singleton and sr.enabled) then perform jjack_private.series_init(mid);end if;
 update jjack_private.rooms set status='closed',updated_at=now() where id=p_room;
 perform jjack_private.room_cleanup();
 return jjack_private.match_rules_snapshot(p_account,mid);
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.expire_online_match(p_match uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare g jjack_private.matches%rowtype; expired_seats int[]; reason text;
begin
 select * into g from jjack_private.matches where id=p_match for update;
 if not found or (g.phase='ended' and not jjack_private.series_is_intermission(p_match)) then return false; end if;
 select array_agg(seat order by seat) into expired_seats from jjack_private.match_players where match_id=p_match and not jjack_private.account_eligible(account_id);
 if expired_seats is not null then reason:='member_unavailable';
 else
 select array_agg(seat order by seat) into expired_seats from jjack_private.match_players where match_id=p_match and last_seen_at<=now()-interval '3 minutes';
 if expired_seats is not null then reason:='disconnect_timeout';
 elsif g.updated_at<=now()-interval '5 minutes' then reason:='idle_timeout';end if;
 end if;
 if reason is null then return false;end if;
 update jjack_private.matches set phase='ended',result=jsonb_build_object('kind','cancelled','reason',reason,'seats',coalesce(expired_seats,'{}'::int[])),revision=revision+1,drawn=null,last_tile=null,passed='{}',updated_at=now() where id=p_match;
 delete from jjack_private.match_responses where match_id=p_match;
 insert into jjack_private.match_events(match_id,revision,kind) values(p_match,g.revision+1,'end');
 return true;
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.touch_online_match(p_account uuid, p_match uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 if not jjack_private.account_eligible(p_account) then return;end if;
 if not exists(select 1 from jjack_private.match_players where match_id=p_match and account_id=p_account and acknowledged_at is null) then return;end if;
 perform jjack_private.expire_online_match(p_match);
 update jjack_private.match_players p set last_seen_at=now()
 where p.match_id=p_match and p.account_id=p_account and p.acknowledged_at is null and p.last_seen_at<=now()-interval '5 seconds'
 and exists(select 1 from jjack_private.matches g where g.id=p_match and (g.phase<>'ended' or jjack_private.series_is_intermission(p_match)));
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.online_match_timeout_tick()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare mid uuid;
begin
 if not exists(select 1 from jjack_private.rollout where singleton and member_access and match_access) then return;end if;
 if not pg_try_advisory_xact_lock(713501,91) then return;end if;
 for mid in select id from jjack_private.matches g where (g.phase<>'ended' or jjack_private.series_is_intermission(g.id)) and (g.updated_at<=now()-interval '5 minutes' or exists(select 1 from jjack_private.match_players p where p.match_id=g.id and (p.last_seen_at<=now()-interval '3 minutes' or not jjack_private.account_eligible(p.account_id)))) order by g.updated_at limit 100 loop
 perform jjack_private.expire_online_match(mid);
 end loop;
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.add_match_presence(p_account uuid, p_snapshot jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare mid uuid; g jjack_private.matches%rowtype; pl jsonb;
begin
 if p_snapshot->'match'->>'id' is null then return p_snapshot;end if;
 mid:=(p_snapshot->'match'->>'id')::uuid;
 if not exists(select 1 from jjack_private.match_players where match_id=mid and account_id=p_account) then return jsonb_build_object('ok',false,'code','not_participant');end if;
 select * into strict g from jjack_private.matches where id=mid;
 select jsonb_agg(x||jsonb_build_object('connection',case when g.phase='ended' and not jjack_private.series_is_intermission(mid) then 'finished' when p.last_seen_at<=now()-interval '30 seconds' then 'away' else 'online' end,'reconnect_until',case when (g.phase<>'ended' or jjack_private.series_is_intermission(mid)) and p.last_seen_at<=now()-interval '30 seconds' then p.last_seen_at+interval '3 minutes' else null end) order by p.seat)
 into pl from jsonb_array_elements(p_snapshot->'match'->'players') x join jjack_private.match_players p on p.match_id=mid and p.seat=(x->>'seat')::integer;
 return jsonb_set(p_snapshot,'{match}',(p_snapshot->'match')||jsonb_build_object('players',pl,'server_time',now(),'idle_until',case when (g.phase<>'ended' or jjack_private.series_is_intermission(mid)) then g.updated_at+interval '5 minutes' else null end),true);
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.online_match_action(p_account uuid, p_match uuid, p_revision bigint, p_action text, p_tile integer DEFAULT NULL::integer, p_claim integer[] DEFAULT '{}'::integer[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare g jjack_private.matches%rowtype; r jsonb; penalty bigint; quitter_seat integer; interim boolean; series_status jsonb;
begin
 if not jjack_private.account_eligible(p_account) then return jsonb_build_object('ok',false,'code','session_invalid');end if;
 if not exists(select 1 from jjack_private.rollout where singleton and match_access) then return jsonb_build_object('ok',false,'code','match_closed');end if;
 perform pg_advisory_xact_lock(713501,91);
 if p_match is null or not exists(select 1 from jjack_private.match_players where match_id=p_match and account_id=p_account and acknowledged_at is null) then return jsonb_build_object('ok',false,'code','not_participant');end if;
 perform jjack_private.touch_online_match(p_account,p_match);
 select * into strict g from jjack_private.matches where id=p_match for update;
 interim:=jjack_private.series_is_intermission(p_match);
 if p_action='leave' then
  if g.phase='ended' and not interim then select coalesce(-sum(amount),0) into penalty from jjack_private.seed_ledger where account_id=p_account and event_key='match_leave:'||p_match::text;return jsonb_build_object('ok',true,'penalty',penalty,'already_ended',true);end if;
  select seat into strict quitter_seat from jjack_private.match_players where match_id=p_match and account_id=p_account;
  select least(balance,50::bigint) into penalty from jjack_private.wallets where account_id=p_account for update;
  if penalty is null then return jsonb_build_object('ok',false,'code','unavailable');end if;
  if penalty>0 then
   insert into jjack_private.seed_ledger(account_id,event_key,amount,reason) values(p_account,'match_leave:'||p_match::text,-penalty,'온라인 대전 중도 이탈');
   update jjack_private.wallets set balance=balance-penalty,updated_at=now() where account_id=p_account;
  end if;
  update jjack_private.matches set phase='ended',result=jsonb_build_object('kind','cancelled','reason','voluntary_leave','seats',array[quitter_seat]),revision=revision+1,drawn=null,last_tile=null,passed='{}',updated_at=now() where id=p_match;
  delete from jjack_private.match_responses where match_id=p_match;
  insert into jjack_private.match_events(match_id,revision,kind) values(p_match,g.revision+1,'end');
  return jsonb_build_object('ok',true,'penalty',penalty);
 end if;
 if p_action='ack' then
  if g.phase<>'ended' or interim then return jsonb_build_object('ok',false,'code','active_match');end if;
  update jjack_private.match_players set acknowledged_at=now() where match_id=p_match and account_id=p_account;
  return jjack_private.room_snapshot(p_account);
 end if;
 if p_action is null or p_action not in ('list','draw','discard','pass','ron','tsumo','chi','pon') then return jsonb_build_object('ok',false,'code','invalid');end if;
 if interim then
  if p_action='pass' and p_revision=g.revision then perform jjack_private.series_confirm_next(p_account,p_match,p_revision);
  elsif p_action<>'list' then return jjack_private.add_match_presence(p_account,jjack_private.match_rules_snapshot(p_account,p_match))||jsonb_build_object('ok',false,'code','stale');end if;
  return jjack_private.add_match_presence(p_account,jjack_private.match_rules_snapshot(p_account,p_match));
 end if;
 if g.phase='ended' then return jjack_private.add_match_presence(p_account,jjack_private.add_match_receipt(p_account,jjack_private.match_rules_snapshot(p_account,p_match)));end if;
 r:=jjack_private.match_action_rules_dev(p_account,p_match,p_revision,p_action,p_tile,p_claim);
 if g.phase<>'ended' and r->>'ok'='true' and r->'match'->>'phase'='ended' then
  if exists(select 1 from jjack_private.match_series_state where match_id=p_match) then
   series_status:=jjack_private.series_record_hand(p_match,(r->'match'->>'revision')::bigint);
   if (series_status->>'finished')::boolean then perform jjack_private.series_settle(p_match);end if;
   r:=jjack_private.match_rules_snapshot(p_account,p_match);
  else perform jjack_private.settle_online_match(p_match);end if;
 end if;
 return jjack_private.add_match_presence(p_account,jjack_private.add_match_receipt(p_account,r));
end $function$;
