-- CPU mixed games: explicit host choice, at least two real players, private bot identities.
-- Keep rollout off until the reward policy and browser integration are approved.
create table jjack_private.cpu_agents (
 account_id uuid primary key references jjack_private.accounts(id),
 created_at timestamptz not null default now()
);
create table jjack_private.cpu_rollout (
 singleton boolean primary key default true check(singleton),
 enabled boolean not null default false,
 reward_percent int not null default 50 check(reward_percent between 0 and 100)
);
insert into jjack_private.cpu_rollout(singleton) values(true);
create table jjack_private.match_cpu_config (
 match_id uuid primary key references jjack_private.matches(id),
 reward_percent int not null check(reward_percent between 0 and 100)
);
alter table jjack_private.cpu_agents enable row level security;
alter table jjack_private.cpu_rollout enable row level security;
alter table jjack_private.match_cpu_config enable row level security;
revoke all on jjack_private.cpu_agents,jjack_private.cpu_rollout,jjack_private.match_cpu_config from public,anon,authenticated;
alter table jjack_private.game_results add column cpu_mixed boolean not null default false;
create function jjack_private.cpu_is_agent(p_account uuid) returns boolean language sql stable set search_path='' as $fn$
 select exists(select 1 from jjack_private.cpu_agents where account_id=p_account)
$fn$;
create function jjack_private.cpu_prepare_room(p_account uuid,p_room uuid) returns jsonb language plpgsql set search_path='' as $fn$
declare r jjack_private.rooms%rowtype; humans int; seat_no int; aid uuid; ident text; pct int;
begin
 if not jjack_private.account_eligible(p_account) or jjack_private.cpu_is_agent(p_account) then return jsonb_build_object('ok',false,'code','session_invalid');end if;
 perform pg_advisory_xact_lock(713501,91);perform jjack_private.room_cleanup();
 select cr.reward_percent into pct from jjack_private.cpu_rollout cr cross join jjack_private.series_rollout sr where cr.singleton and cr.enabled and sr.singleton and sr.enabled;
 if pct is null then return jsonb_build_object('ok',false,'code','cpu_closed');end if;
 select * into r from jjack_private.rooms where id=p_room and status='waiting' for update;
 if not found then return jsonb_build_object('ok',false,'code','room_missing');end if;
 if r.host_id<>p_account then return jsonb_build_object('ok',false,'code','host_only');end if;
 select count(*) into humans from jjack_private.room_seats s where s.room_id=p_room and not jjack_private.cpu_is_agent(s.account_id);
 if humans<2 or humans>=r.capacity or exists(select 1 from jjack_private.room_seats s where s.room_id=p_room and (jjack_private.cpu_is_agent(s.account_id) or (s.account_id<>p_account and not s.ready))) then return jsonb_build_object('ok',false,'code','not_ready');end if;
 for seat_no in select n from generate_series(1,r.capacity) n where not exists(select 1 from jjack_private.room_seats s where s.room_id=p_room and s.seat=n) order by n loop
  select a.account_id into aid from jjack_private.cpu_agents a where jjack_private.account_eligible(a.account_id)
    and not exists(select 1 from jjack_private.room_seats s where s.account_id=a.account_id)
    and jjack_private.pending_match(a.account_id) is null order by a.created_at,a.account_id limit 1;
  if aid is null then
   ident:=encode(extensions.gen_random_bytes(6),'hex');
   insert into jjack_private.accounts(nickname,password_hash,status,is_test,test_login_name,approved_at)
   values('CPU-'||ident,'!internal-cpu-no-login!','approved',true,'테스트-CPU'||ident,now()) returning id into aid;
   insert into jjack_private.cpu_agents(account_id) values(aid);
  end if;
  insert into jjack_private.room_seats(room_id,account_id,seat,ready) values(p_room,aid,seat_no,true);
 end loop;
 return jsonb_build_object('ok',true,'reward_percent',pct);
end $fn$;
create function jjack_private.cpu_close_agents(p_match uuid) returns void language plpgsql set search_path='' as $fn$
begin
 if exists(select 1 from jjack_private.matches where id=p_match and phase='ended') and not jjack_private.series_is_intermission(p_match) then
  update jjack_private.match_players set acknowledged_at=coalesce(acknowledged_at,now()) where match_id=p_match and jjack_private.cpu_is_agent(account_id);
 end if;
end $fn$;
create function jjack_private.cpu_public_tiles(p_match uuid,p_start bigint) returns integer[] language sql stable set search_path='' as $fn$
 select coalesce(array_agg(distinct x),'{}'::int[]) from (
 select unnest(discards||open_tiles) x from jjack_private.match_players where match_id=p_match
 union all select tile from jjack_private.match_events where match_id=p_match and revision>=p_start and kind='discard' and tile is not null
 ) q
$fn$;
create function jjack_private.cpu_ready_value(p_hand integer[],p_mode text,p_dora int,p_open int[],p_public int[]) returns integer[] language plpgsql immutable set search_path='' as $fn$
declare future int; s jsonb; outs int:=0; strength int:=0;
begin
 for future in select v from generate_series(4,47) v where v<>p_dora and not v=any(p_hand||p_open||p_public) loop
  s:=jjack_private.score_hand(array_append(p_hand,future),p_mode,p_dora/4,p_open);
  if s->>'valid'='true' then outs:=outs+1;strength:=strength+(s->>'points')::int;end if;
 end loop;
 return array[outs,strength];
end $fn$;
create function jjack_private.cpu_choose_claim(p_match uuid,p_account uuid,p_public int[]) returns jsonb language plpgsql stable set search_path='' as $fn$
declare g jjack_private.matches%rowtype; own jjack_private.match_players%rowtype; opt jsonb; cl int[]; h int[]; o int[]; discard int; base int[]; val int[]; chosen jsonb;
begin
 select * into strict g from jjack_private.matches where id=p_match;
 select * into strict own from jjack_private.match_players where match_id=p_match and account_id=p_account;
 if g.phase<>'response' or g.last_tile is null then return null;end if;
 base:=jjack_private.cpu_ready_value(own.hand,g.mode,g.dora,own.open_tiles,p_public);
 for opt in select x from jsonb_array_elements(jjack_private.match_claim_options(p_match,p_account)) x order by x->>'kind',x->'tiles' limit 6 loop
  select array_agg(v::int order by v::int) into cl from jsonb_array_elements_text(opt->'tiles') v;
  if cardinality(cl)<>2 then continue;end if;
  h:=array_remove(array_remove(own.hand,cl[1]),cl[2]);o:=array_append(cl,g.last_tile);
  discard:=jjack_private.cpu_choose_discard(h,g.mode,g.dora,o,p_public);
  if discard is null then continue;end if;
  val:=jjack_private.cpu_ready_value(array_remove(h,discard),g.mode,g.dora,o,p_public||discard);
  if val>base then base:=val;chosen:=opt;end if;
 end loop;
 return chosen;
end $fn$;
create function jjack_private.cpu_tick(p_match uuid) returns boolean language plpgsql set search_path='' as $fn$
declare g jjack_private.matches%rowtype; st jjack_private.match_series_state%rowtype; own jjack_private.match_players%rowtype; cmd text; tile int; cl int[]:='{}'; public_tiles int[]; opt jsonb; r jsonb; status jsonb; b record; advanced boolean:=false;
begin
 if not exists(select 1 from jjack_private.match_cpu_config where match_id=p_match) then return false;end if;
 select * into strict g from jjack_private.matches where id=p_match for update;
 select * into strict st from jjack_private.match_series_state where match_id=p_match;
 if g.phase='ended' then
  if not jjack_private.series_is_intermission(p_match) then perform jjack_private.cpu_close_agents(p_match);return false;end if;
  for b in select p.account_id,p.seat from jjack_private.match_players p where p.match_id=p_match and jjack_private.cpu_is_agent(p.account_id) and not exists(select 1 from jjack_private.match_series_ready r where r.match_id=p_match and r.hand_no=st.hand_no and r.seat=p.seat) order by p.seat loop
   status:=jjack_private.series_confirm_next(b.account_id,p_match,g.revision);advanced:=true;
   if (status->>'advanced')::boolean then exit;end if;
  end loop;
  return advanced;
 end if;
 if g.phase='response' then
  select p.* into own from jjack_private.match_players p where p.match_id=p_match and p.seat<>g.turn_seat and not p.seat=any(g.passed) and jjack_private.cpu_is_agent(p.account_id) order by p.seat limit 1;
 else
  select p.* into own from jjack_private.match_players p where p.match_id=p_match and p.seat=g.turn_seat and jjack_private.cpu_is_agent(p.account_id);
 end if;
 if not found then return false;end if;
 if g.phase='draw' then cmd:='draw';
 elsif g.phase='discard' then
  if jjack_private.match_win_score(p_match,own.account_id,'tsumo') is not null then cmd:='tsumo';
  else public_tiles:=jjack_private.cpu_public_tiles(p_match,st.hand_start_revision);tile:=jjack_private.cpu_choose_discard(own.hand,g.mode,g.dora,own.open_tiles,public_tiles);if tile is null then raise exception 'CPU no legal discard';end if;cmd:='discard';end if;
 elsif g.phase='response' then
  if jjack_private.match_win_score(p_match,own.account_id,'ron') is not null then cmd:='ron';
  else public_tiles:=jjack_private.cpu_public_tiles(p_match,st.hand_start_revision);opt:=jjack_private.cpu_choose_claim(p_match,own.account_id,public_tiles);if opt is null then cmd:='pass';else cmd:=opt->>'kind';select array_agg(v::int order by v::int) into cl from jsonb_array_elements_text(opt->'tiles') v;end if;end if;
 else return false;end if;
 r:=jjack_private.match_action_rules_dev(own.account_id,p_match,g.revision,cmd,tile,cl);
 if r->>'ok' is distinct from 'true' then raise exception 'CPU action failed: %',r->>'code';end if;
 if r->'match'->>'phase'='ended' then
  status:=jjack_private.series_record_hand(p_match,(r->'match'->>'revision')::bigint);
  if (status->>'finished')::boolean then perform jjack_private.series_settle(p_match);end if;
 end if;
 return true;
end $fn$;
revoke execute on function jjack_private.cpu_is_agent(uuid),jjack_private.cpu_prepare_room(uuid,uuid),jjack_private.cpu_close_agents(uuid),jjack_private.cpu_public_tiles(uuid,bigint),jjack_private.cpu_ready_value(integer[],text,integer,integer[],integer[]),jjack_private.cpu_choose_claim(uuid,uuid,integer[]),jjack_private.cpu_tick(uuid) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION jjack_private.online_room_action(p_account uuid, p_action text, p_room uuid DEFAULT NULL::uuid, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare mid uuid; outdata jsonb; enabled boolean; cpu_data jsonb;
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
 begin
 if p_data->'fill_cpu'='true'::jsonb then
  cpu_data:=jjack_private.cpu_prepare_room(p_account,p_room);
  if cpu_data->>'ok' is distinct from 'true' then return cpu_data;end if;
 end if;
 outdata:=jjack_private.match_start_dev(p_account,p_room);
 if outdata->>'ok' is distinct from 'true' then raise exception using errcode='ZX003',message='Start rejected';end if;
 exception when sqlstate 'ZX003' then return outdata;end;
 mid:=(outdata->'match'->>'id')::uuid;
 if exists(select 1 from jjack_private.series_rollout sr where sr.singleton and sr.enabled) then perform jjack_private.series_init(mid);end if;
 if cpu_data->>'ok'='true' then insert into jjack_private.match_cpu_config(match_id,reward_percent) values(mid,(cpu_data->>'reward_percent')::int);end if;
 update jjack_private.rooms set status='closed',updated_at=now() where id=p_room;
 perform jjack_private.room_cleanup();
 return jjack_private.match_rules_snapshot(p_account,mid);
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.room_snapshot(p_account uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
select jsonb_build_object('ok',true,'server_time',now(),'rooms',coalesce((select jsonb_agg(x order by x.created_at desc) from (select r.id,r.title,r.mode,r.capacity,r.assist,r.created_at,a.nickname as host,(select count(*) from jjack_private.room_seats s where s.room_id=r.id) as occupied from jjack_private.rooms r join jjack_private.accounts a on a.id=r.host_id where r.status='waiting' order by r.created_at desc limit 100) x),'[]'::jsonb),'room',(select jsonb_build_object('id',r.id,'title',r.title,'mode',r.mode,'capacity',r.capacity,'assist',r.assist,'is_host',r.host_id=p_account,'ready',s.ready,'can_start',r.host_id=p_account and (select count(*) from jjack_private.room_seats z where z.room_id=r.id)=r.capacity and not exists(select 1 from jjack_private.room_seats z where z.room_id=r.id and z.account_id<>r.host_id and not z.ready),'can_fill_cpu',r.host_id=p_account and exists(select 1 from jjack_private.cpu_rollout cr cross join jjack_private.series_rollout sr where cr.singleton and cr.enabled and sr.singleton and sr.enabled) and (select count(*) from jjack_private.room_seats z where z.room_id=r.id) between 2 and r.capacity-1 and not exists(select 1 from jjack_private.room_seats z where z.room_id=r.id and z.account_id<>r.host_id and not z.ready),'seats',(select jsonb_agg(jsonb_build_object('seat',z.seat,'nickname',a.nickname,'ready',z.ready,'host',z.account_id=r.host_id,'self',z.account_id=p_account,'look',coalesce(ap.equipped,'{}'::jsonb)) order by z.seat) from jjack_private.room_seats z join jjack_private.accounts a on a.id=z.account_id left join jjack_private.appearance ap on ap.account_id=z.account_id where z.room_id=r.id)) from jjack_private.room_seats s join jjack_private.rooms r on r.id=s.room_id where s.account_id=p_account and r.status='waiting'))
$function$;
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
 select jsonb_agg(x||jsonb_build_object('open',jjack_private.tiles_json(p.open_tiles))||case when jjack_private.cpu_is_agent(p.account_id) then jsonb_build_object('cpu',true,'nickname','CPU 참새 '||p.seat) else '{}'::jsonb end order by p.seat) into pl from jsonb_array_elements(snap->'match'->'players') x join jjack_private.match_players p on p.match_id=p_match and p.seat=(x->>'seat')::integer;
 return jsonb_set(snap,'{match}',(snap->'match')||jsonb_build_object('players',pl,'controls',controls,'result',g.result)||case when exists(select 1 from jjack_private.match_series_state where match_id=p_match) then jsonb_build_object('series',jjack_private.series_snapshot_info(p_account,p_match)) else '{}'::jsonb end);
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
 select jsonb_agg(x||jsonb_build_object('connection',case when jjack_private.cpu_is_agent(p.account_id) then 'cpu' when g.phase='ended' and not jjack_private.series_is_intermission(mid) then 'finished' when p.last_seen_at<=now()-interval '30 seconds' then 'away' else 'online' end,'reconnect_until',case when not jjack_private.cpu_is_agent(p.account_id) and (g.phase<>'ended' or jjack_private.series_is_intermission(mid)) and p.last_seen_at<=now()-interval '30 seconds' then p.last_seen_at+interval '3 minutes' else null end) order by p.seat)
 into pl from jsonb_array_elements(p_snapshot->'match'->'players') x join jjack_private.match_players p on p.match_id=mid and p.seat=(x->>'seat')::integer;
 return jsonb_set(p_snapshot,'{match}',(p_snapshot->'match')||jsonb_build_object('players',pl,'server_time',now(),'idle_until',case when (g.phase<>'ended' or jjack_private.series_is_intermission(mid)) then g.updated_at+interval '5 minutes' else null end),true);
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
 select array_agg(seat order by seat) into expired_seats from jjack_private.match_players where match_id=p_match and not jjack_private.cpu_is_agent(account_id) and last_seen_at<=now()-interval '3 minutes';
 if expired_seats is not null then reason:='disconnect_timeout';
 elsif g.updated_at<=now()-interval '5 minutes' then reason:='idle_timeout';end if;
 end if;
 if reason is null then return false;end if;
 update jjack_private.matches set phase='ended',result=jsonb_build_object('kind','cancelled','reason',reason,'seats',coalesce(expired_seats,'{}'::int[])),revision=revision+1,drawn=null,last_tile=null,passed='{}',updated_at=now() where id=p_match;
 delete from jjack_private.match_responses where match_id=p_match;
 insert into jjack_private.match_events(match_id,revision,kind) values(p_match,g.revision+1,'end');
 perform jjack_private.cpu_close_agents(p_match);
 return true;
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
 for mid in select id from jjack_private.matches g where (g.phase<>'ended' or jjack_private.series_is_intermission(g.id)) and (g.updated_at<=now()-interval '5 minutes' or exists(select 1 from jjack_private.match_players p where p.match_id=g.id and not jjack_private.cpu_is_agent(p.account_id) and (p.last_seen_at<=now()-interval '3 minutes' or not jjack_private.account_eligible(p.account_id)))) order by g.updated_at limit 100 loop
 perform jjack_private.expire_online_match(mid);
 end loop;
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.online_match_action_core(p_account uuid, p_match uuid, p_revision bigint, p_action text, p_tile integer DEFAULT NULL::integer, p_claim integer[] DEFAULT '{}'::integer[])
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
CREATE OR REPLACE FUNCTION jjack_private.online_match_action(p_account uuid,p_match uuid,p_revision bigint,p_action text,p_tile integer default null,p_claim integer[] default '{}') returns jsonb language plpgsql set search_path='' as $fn$
declare r jsonb;
begin
 if jjack_private.cpu_is_agent(p_account) then return jsonb_build_object('ok',false,'code','session_invalid');end if;
 r:=jjack_private.online_match_action_core(p_account,p_match,p_revision,p_action,p_tile,p_claim);
 if r->>'ok'='true' and exists(select 1 from jjack_private.match_cpu_config where match_id=p_match) then
  if p_action='leave' then perform jjack_private.cpu_close_agents(p_match);
  elsif r->'match'->>'id' is not null then
   begin
    perform jjack_private.cpu_tick(p_match);
    return jjack_private.add_match_presence(p_account,jjack_private.add_match_receipt(p_account,jjack_private.match_rules_snapshot(p_account,p_match)));
   exception when others then return r||jsonb_build_object('cpu_retry',true);end;
  end if;
 end if;
 return r;
end $fn$;
revoke execute on function jjack_private.online_match_action_core(uuid,uuid,bigint,text,integer,integer[]) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION jjack_private.series_settle(p_match uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare g jjack_private.matches%rowtype; st jjack_private.match_series_state%rowtype; p record; best jsonb; raw int; bonus int; labels text[]; wtype text; outcome text; maxp int; minp int; chi_count int; pon_count int; r jsonb;
begin
 select * into strict g from jjack_private.matches where id=p_match for update;
 if g.rewards_settled_at is not null then return;end if;
 select * into strict st from jjack_private.match_series_state where match_id=p_match;
 if g.phase<>'ended' or st.hand_no<>st.hand_total or g.result->>'kind' not in ('draw','ron','tsumo') or (select count(*) from jjack_private.match_series_hands where match_id=p_match)<>st.hand_total then raise exception 'Series not complete';end if;
 if (select count(*) from jjack_private.match_players where match_id=p_match)<>g.capacity then raise exception 'Incomplete series roster';end if;
 select max(points),min(points) into maxp,minp from jjack_private.match_players where match_id=p_match;
 for p in select account_id,seat,points from jjack_private.match_players where match_id=p_match order by account_id loop
  if jjack_private.cpu_is_agent(p.account_id) or not jjack_private.account_eligible(p.account_id) then continue;end if;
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
 perform jjack_private.cpu_close_agents(p_match);
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.record_series_result(p_game uuid, p_account uuid, p_kind text, p_mode text, p_outcome text, p_type text, p_score integer, p_dealer integer, p_assist boolean, p_parts text[], p_chi integer, p_pon integer, p_final_points integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg jjack_private.reward_settings%rowtype; total integer:=0; earned integer:=0; tier integer:=0; today date:=(now() at time zone 'Asia/Seoul')::date; prior jjack_private.game_results%rowtype; cpu_pct int; mixed boolean;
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
 total:=cfg.online_completion;
 if total>0 and not jjack_private.repeat_completion_allowed(p_game) then
 insert into jjack_private.admin_audit(actor_id,account_id,action,detail) values('00000000-0000-0000-0000-000000000000'::uuid,p_account,'economy_repeat_guard',jsonb_build_object('actor_type','system_rule','match_id',p_game,'before',total,'after',0,'rule','same_roster_5_prior_under_45s_in_10m'));
 total:=0;
 end if;
 if p_outcome='win' then
 select seeds into tier from jjack_private.reward_tiers where min_score<=p_score and p_score>0 order by min_score desc limit 1;
 total:=total+coalesce(tier,0);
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
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.record_verified_result(p_game uuid, p_account uuid, p_kind text, p_mode text, p_outcome text, p_type text, p_score integer, p_dealer integer, p_assist boolean, p_parts text[], p_chi integer, p_pon integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg jjack_private.reward_settings%rowtype; total integer:=0; earned integer:=0; tier integer:=0; today date:=(now() at time zone 'Asia/Seoul')::date; prior jjack_private.game_results%rowtype;
begin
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
 select seeds into tier from jjack_private.reward_tiers where min_score<=p_score order by min_score desc limit 1;
 total:=total+coalesce(tier,0);
 if not exists(select 1 from jjack_private.game_results where account_id=p_account and kind='online' and outcome='win' and reward_day=today and not cpu_mixed) then total:=total+cfg.daily_first_win; end if;
 end if;
 end if;
 insert into jjack_private.game_results(game_id,account_id,kind,mode,outcome,win_type,score,dealer_bonus,assist,parts,chi,pon,reward_day,reward) values(p_game,p_account,p_kind,p_mode,p_outcome,p_type,p_score,p_dealer,p_assist,coalesce(p_parts,'{}'),p_chi,p_pon,today,total);
 if total>0 then
 insert into jjack_private.seed_ledger(account_id,event_key,amount,reason) values(p_account,'game:'||p_game::text,total,'검증된 게임 보상');
 update jjack_private.wallets set balance=balance+total,updated_at=now() where account_id=p_account;
 end if;
 return jsonb_build_object('ok',true,'reward',total);
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.login_account(p_name text, p_password text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_key text; v_limit jjack_private.login_limits%rowtype; v_id uuid; v_hash text; v_token text; v_nick text; v_balance bigint; v_valid boolean:=false;
begin
 if p_name is null or p_password is null or char_length(btrim(p_name)) not between 1 and 80 or char_length(p_password) not between 4 and 8 or octet_length(p_password)>72 then return jsonb_build_object('ok',false); end if;
 v_key:=encode(extensions.digest(lower(btrim(p_name)),'sha256'),'hex');
 insert into jjack_private.login_limits(key_hash) values(v_key) on conflict do nothing;
 select * into strict v_limit from jjack_private.login_limits where key_hash=v_key for update;
 if v_limit.blocked_until>now() then return jsonb_build_object('ok',false,'retry_later',true); end if;
 if v_limit.window_start<now()-interval '15 minutes' then
   update jjack_private.login_limits set failures=0,window_start=now(),blocked_until=null where key_hash=v_key;
   v_limit.failures:=0;
 end if;
 select a.id,a.password_hash,a.nickname,w.balance into v_id,v_hash,v_nick,v_balance
 from jjack_private.accounts a join jjack_private.wallets w on w.account_id=a.id
 where lower(a.nickname)=lower(btrim(p_name)) and a.status='approved' and not jjack_private.cpu_is_agent(a.id) and jjack_private.account_eligible(a.id);
 if v_id is not null then v_valid:=extensions.crypt(p_password,v_hash)=v_hash; else perform extensions.crypt(p_password,extensions.gen_salt('bf',12)); end if;
 if not v_valid then
   update jjack_private.login_limits set failures=v_limit.failures+1,blocked_until=case when v_limit.failures+1>=5 then now()+interval '15 minutes' else null end where key_hash=v_key;
   return jsonb_build_object('ok',false);
 end if;
 delete from jjack_private.login_limits where key_hash=v_key;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 insert into jjack_private.sessions(token_hash,account_id,expires_at) values(encode(extensions.digest(v_token,'sha256'),'hex'),v_id,now()+interval '24 hours');
 return jsonb_build_object('ok',true,'token',v_token,'nickname',v_nick,'balance',v_balance);
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.session_account(p_token text)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_id uuid; v_hash text;
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
 v_hash:=encode(extensions.digest(p_token,'sha256'),'hex');
 select account_id into v_id from jjack_private.sessions where token_hash=v_hash and revoked_at is null and expires_at>now();
 if v_id is null then return null; end if;
 if jjack_private.cpu_is_agent(v_id) or not jjack_private.account_eligible(v_id) then
 update jjack_private.sessions set revoked_at=now() where token_hash=v_hash;
 return null;
 end if;
 return v_id;
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.records_snapshot(p_account uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare missions jsonb; stats jsonb; history jsonb;
begin
 perform jjack_private.refresh_missions(p_account);
 select coalesce(jsonb_agg(case when m.secret and p.completed_at is null then jsonb_build_object('id','hidden-'||m.sort_order,'secret',true,'category',m.category,'name','숨겨진 도감','description','조건을 달성하면 공개돼요.','target',null,'progress',null,'reward',null,'completed',false,'claimed',false) else jsonb_build_object('id',m.mission_id,'category',m.category,'name',m.name,'description',m.description,'target',m.target,'progress',p.progress,'reward',m.reward,'secret',m.secret,'completed',p.completed_at is not null,'claimed',p.claimed_at is not null) end order by m.sort_order),'[]'::jsonb) into missions
 from jjack_private.mission_catalog m join jjack_private.mission_progress p using(mission_id) where p.account_id=p_account;
 select coalesce(jsonb_object_agg(kind,summary),'{}'::jsonb) into stats from (select k.kind,jsonb_build_object('games',count(g.game_id),'wins',count(*) filter(where g.outcome='win'),'losses',count(*) filter(where g.outcome='loss'),'draws',count(*) filter(where g.outcome='draw'),'best',coalesce(max(g.score+g.dealer_bonus),0),'earned',coalesce(sum(g.reward),0)) summary from (values('practice'),('online')) k(kind) left join jjack_private.game_results g on g.account_id=p_account and g.kind=k.kind group by k.kind) s;
 select coalesce(jsonb_agg(to_jsonb(h) order by h.finished_at desc,h.game_id desc),'[]'::jsonb) into history from (select game_id,kind,mode,outcome,win_type,score,dealer_bonus,assist,parts,reward,finished_at,series_final_points,cpu_mixed from jjack_private.game_results where account_id=p_account order by finished_at desc,game_id desc limit 30) h;
 return jjack_private.economy_snapshot(p_account)||jsonb_build_object('missions',missions,'stats',stats,'history',history);
end $function$;
CREATE OR REPLACE FUNCTION public.jjack_owner_portal(p_actor uuid, p_action text, p_account uuid DEFAULT NULL::uuid, p_nickname text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare result jsonb;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_account is not null and jjack_private.cpu_is_agent(p_account) then return jsonb_build_object('ok',false,'code','not_member');end if;
 case p_action
 when 'list' then
 select coalesce(jsonb_agg(x order by x.created_at desc),'[]'::jsonb) into result
 from (select a.id,a.nickname,a.status,a.created_at,a.approved_at,case when a.is_test then a.test_login_name else m.name end as member_name,m.joined_at as dott_joined_at,(a.is_test or coalesce(m.member_status='active',false)) as dott_active,a.is_test,coalesce(w.balance,0) as balance
 from jjack_private.accounts a left join public.attendance_members m on m.id=a.dott_member_id left join jjack_private.wallets w on w.account_id=a.id where not jjack_private.cpu_is_agent(a.id)) x;
 return jsonb_build_object('accounts',result);
 when 'approve' then return jsonb_build_object('ok',jjack_private.review_account(p_actor,p_account,true));
 when 'reject' then return jsonb_build_object('ok',jjack_private.review_account(p_actor,p_account,false));
 when 'rename' then return jsonb_build_object('ok',jjack_private.rename_account(p_actor,p_account,p_nickname));
 when 'suspend' then return jjack_private.manage_account_access(p_actor,p_account,p_action);
 when 'restore' then return jjack_private.manage_account_access(p_actor,p_account,p_action);
 when 'archive' then return jjack_private.manage_account_access(p_actor,p_account,p_action);
 else raise exception 'Unknown operation' using errcode='22023';
 end case;
end $function$;
CREATE OR REPLACE FUNCTION public.jjack_test_admin(p_actor uuid, p_action text, p_account uuid DEFAULT NULL::uuid, p_login_name text DEFAULT NULL::text, p_nickname text DEFAULT NULL::text, p_password text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare aid uuid; target integer; old_balance bigint; old_count bigint;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_account is not null and jjack_private.cpu_is_agent(p_account) then return jsonb_build_object('ok',false,'code','not_test');end if;
 if p_action='create_test' then
  if p_login_name is null or p_login_name !~ '^테스트-[가-힣A-Za-z0-9_-]{1,15}$' or p_nickname is null or char_length(btrim(p_nickname)) not between 1 and 20 or p_password is null or char_length(p_password) not between 4 and 8 or octet_length(p_password)>72 then return jsonb_build_object('ok',false,'code','invalid'); end if;
  if exists(select 1 from public.attendance_members where lower(btrim(name))=lower(p_login_name)) then return jsonb_build_object('ok',false,'code','invalid'); end if;
  select signup_seeds into strict target from jjack_private.reward_settings where singleton;
  insert into jjack_private.accounts(is_test,test_login_name,nickname,password_hash,status,approved_at,approved_by) values(true,p_login_name,btrim(p_nickname),extensions.crypt(p_password,extensions.gen_salt('bf',12)),'approved',now(),p_actor) returning id into aid;
  insert into jjack_private.wallets(account_id,balance) values(aid,target);
  if target>0 then insert into jjack_private.seed_ledger(account_id,event_key,amount,reason) values(aid,'signup',target,'테스트 가입 지급'); end if;
  insert into jjack_private.appearance(account_id) values(aid);
  insert into jjack_private.admin_audit(actor_id,account_id,action) values(p_actor,aid,'create_test');
  return jsonb_build_object('ok',true,'account',aid,'balance',target);
 elsif p_action='reset_test' then
  perform pg_advisory_xact_lock(713501,91);
  select id into aid from jjack_private.accounts where id=p_account and is_test and status in ('approved','suspended') for update;
  if aid is null then return jsonb_build_object('ok',false,'code','not_test'); end if;
  if exists(select 1 from jjack_private.room_seats where account_id=aid) or jjack_private.pending_match(aid) is not null then return jsonb_build_object('ok',false,'code','active_match'); end if;
  if exists(select 1 from jjack_private.sessions where account_id=aid and revoked_at is null and expires_at>now()) then return jsonb_build_object('ok',false,'code','active_session'); end if;
  select balance into strict old_balance from jjack_private.wallets where account_id=aid for update;
  select signup_seeds into strict target from jjack_private.reward_settings where singleton;
  select count(*) into old_count from jjack_private.game_results where account_id=aid;
  delete from jjack_private.game_results where account_id=aid;
  update jjack_private.wallets set balance=target,updated_at=now() where account_id=aid;
  if target<>old_balance then insert into jjack_private.seed_ledger(account_id,event_key,amount,reason) values(aid,'test_reset:'||gen_random_uuid()::text,target-old_balance,'테스트 초기화'); end if;
  insert into jjack_private.admin_audit(actor_id,account_id,action,detail) values(p_actor,aid,'reset_test',jsonb_build_object('before',old_balance,'after',target,'cleared_results',old_count));
  return jsonb_build_object('ok',true,'balance',target,'cleared_results',old_count);
 else return jsonb_build_object('ok',false,'code','invalid');
 end if;
end $function$;
