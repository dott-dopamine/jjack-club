-- Isolated backend foundation: no live RPC routes or settlement changes.
create table jjack_private.match_series_state (
 match_id uuid primary key references jjack_private.matches(id),
 hand_no integer not null check(hand_no between 1 and 20),
 hand_total integer not null check(hand_total in (8,12,16,20)),
 dealer_seat integer not null check(dealer_seat between 1 and 5),
 hand_start_revision bigint not null check(hand_start_revision>=0),
 check(hand_no<=hand_total)
);

alter table jjack_private.match_series_state enable row level security;

create table jjack_private.match_series_hands (
 match_id uuid not null references jjack_private.match_series_state(match_id),
 hand_no integer not null,
 dealer_seat integer not null,
 start_revision bigint not null,
 end_revision bigint not null,
 result jsonb not null,
 standings jsonb not null,
 finished_at timestamptz not null default now(),
 primary key(match_id,hand_no)
);

alter table jjack_private.match_series_hands enable row level security;

create function jjack_private.series_init(p_match uuid) returns jsonb
language plpgsql set search_path='' as $fn$
declare g jjack_private.matches%rowtype;
begin
 select * into strict g from jjack_private.matches where id=p_match for update;
 if g.phase<>'draw' or g.revision<>0 or g.rewards_settled_at is not null then raise exception 'Series must start from fresh match';end if;
 insert into jjack_private.match_series_state(match_id,hand_no,hand_total,dealer_seat,hand_start_revision)
 values(p_match,1,g.capacity*4,g.turn_seat,g.revision) on conflict(match_id) do nothing;
 return jsonb_build_object('hand_no',1,'hand_total',g.capacity*4,'round',1,'dealer',g.turn_seat);
end $fn$;

create function jjack_private.series_record_hand(p_match uuid,p_revision bigint) returns jsonb
language plpgsql set search_path='' as $fn$
declare g jjack_private.matches%rowtype; st jjack_private.match_series_state%rowtype; standings jsonb; prior jjack_private.match_series_hands%rowtype;
begin
 select * into strict g from jjack_private.matches where id=p_match for update;
 select * into strict st from jjack_private.match_series_state where match_id=p_match for update;
 if g.revision is distinct from p_revision or g.phase<>'ended' or g.result->>'kind' not in ('draw','ron','tsumo') or g.rewards_settled_at is not null then raise exception 'Invalid hand completion';end if;
 if g.result->>'kind'='draw' and cardinality(g.wall)<>0 then raise exception 'Unverified draw';end if;
 select jsonb_agg(jsonb_build_object('seat',seat,'points',points,'rank',rank) order by seat) into standings from
 (select seat,points,dense_rank() over(order by points desc) rank from jjack_private.match_players where match_id=p_match) s;
 insert into jjack_private.match_series_hands(match_id,hand_no,dealer_seat,start_revision,end_revision,result,standings)
 values(p_match,st.hand_no,st.dealer_seat,st.hand_start_revision,g.revision,g.result,standings)
 on conflict(match_id,hand_no) do nothing;
 select * into strict prior from jjack_private.match_series_hands where match_id=p_match and hand_no=st.hand_no;
 if prior.end_revision<>g.revision then raise exception 'Hand revision conflict';end if;
 return jsonb_build_object('hand_no',st.hand_no,'hand_total',st.hand_total,'round',1+(st.hand_no-1)/g.capacity,'finished',st.hand_no=st.hand_total,'standings',prior.standings);
end $fn$;

create function jjack_private.series_next_hand(p_match uuid,p_revision bigint) returns jsonb
language plpgsql set search_path='' as $fn$
declare g jjack_private.matches%rowtype; st jjack_private.match_series_state%rowtype; deck integer[]; sz integer; nxt integer; nr bigint; s record;
begin
 select * into strict g from jjack_private.matches where id=p_match for update;
 select * into strict st from jjack_private.match_series_state where match_id=p_match for update;
 if g.revision is distinct from p_revision or g.phase<>'ended' or g.rewards_settled_at is not null or st.hand_no>=st.hand_total then raise exception 'Invalid series advance';end if;
 if not exists(select 1 from jjack_private.match_series_hands where match_id=p_match and hand_no=st.hand_no and end_revision=g.revision) then raise exception 'Previous hand not recorded';end if;
 select coalesce(min(seat) filter(where seat>st.dealer_seat),min(seat)) into nxt from jjack_private.match_players where match_id=p_match;
 if nxt is null or (select count(*) from jjack_private.match_players where match_id=p_match)<>g.capacity then raise exception 'Invalid roster';end if;
 nr:=g.revision+1;
 sz:=case when g.mode='small' then 7 else 5 end;
 select array_agg(n order by extensions.gen_random_bytes(16)) into deck from generate_series(4,47) n;
 for s in select account_id,row_number() over(order by seat) rn from jjack_private.match_players where match_id=p_match loop
  update jjack_private.match_players set hand=deck[2+(s.rn-1)*sz:1+s.rn*sz],discards='{}',open_tiles='{}',win_locked=false
  where match_id=p_match and account_id=s.account_id;
 end loop;
 delete from jjack_private.match_responses where match_id=p_match;
 update jjack_private.matches set wall=deck[2+g.capacity*sz:44],dora=deck[1],turn_seat=nxt,phase='draw',revision=nr,drawn=null,last_tile=null,passed='{}',result=null,updated_at=now() where id=p_match;
 update jjack_private.match_series_state set hand_no=hand_no+1,dealer_seat=nxt,hand_start_revision=nr where match_id=p_match;
 insert into jjack_private.match_events(match_id,revision,kind,seat) values(p_match,nr,'shuffle',nxt);
 return jsonb_build_object('hand_no',st.hand_no+1,'hand_total',st.hand_total,'round',1+st.hand_no/g.capacity,'dealer',nxt,'revision',nr);
end $fn$;

CREATE OR REPLACE FUNCTION jjack_private.series_finish_rules(p_match uuid, p_seat integer, p_kind text, p_score jsonb, p_loser integer DEFAULT NULL::integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare g jjack_private.matches%rowtype; dealer int; bonus int; raw int; finalpoints int; pay int; amount int; received int:=0; p record; winhand int[]; opened int[];
begin
 select * into strict g from jjack_private.matches where id=p_match for update;
 if g.phase='ended' then raise exception 'Match already ended';end if;
 select seat into strict dealer from jjack_private.match_events where match_id=p_match and revision=coalesce((select hand_start_revision from jjack_private.match_series_state where match_id=p_match),0) and kind='shuffle';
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

CREATE OR REPLACE FUNCTION jjack_private.series_win_score(p_match uuid, p_account uuid, p_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare g jjack_private.matches%rowtype; own jjack_private.match_players%rowtype; s jsonb;
begin
 select * into g from jjack_private.matches where id=p_match;
 if not found then return null;end if;
 select * into own from jjack_private.match_players where match_id=p_match and account_id=p_account;
 if not found or own.win_locked then return null;end if;
 if p_type='tsumo' then
 if g.phase<>'discard' or g.turn_seat<>own.seat or g.drawn is null then return null;end if;
 s:=jjack_private.score_hand(own.hand,g.mode,g.dora/4,own.open_tiles);
 elsif p_type='ron' then
 if g.phase<>'response' or g.turn_seat=own.seat or own.seat=any(g.passed) or g.last_tile is null then return null;end if;
 if exists(select 1 from jjack_private.match_events where match_id=p_match and kind='discard' and seat=own.seat and tile/4=g.last_tile/4 and revision>=coalesce((select hand_start_revision from jjack_private.match_series_state where match_id=p_match),0)) then return null;end if;
 s:=jjack_private.score_hand(array_append(own.hand,g.last_tile),g.mode,g.dora/4,own.open_tiles);
 else return null;end if;
 if s->>'valid'='true' then return s;end if;
 return null;
end $function$;


create function jjack_private.cpu_choose_discard(p_hand integer[],p_mode text,p_dora integer,p_open integer[] default '{}',p_public integer[] default '{}')
returns integer language plpgsql immutable set search_path='' as $fn$
declare candidate int; future int; rest int[]; s jsonb; outs int; strength int; shape int; retain int; best_outs int:=-1; best_strength int:=-1; best_shape int:=-1; best_retain int:=-1; chosen int; target int;
begin
 target:=case when p_mode='small' then 8 else 6 end;
 if p_mode not in ('base','small','large') or p_dora not between 4 and 47 or p_hand is null or p_open is null or p_public is null or cardinality(p_hand)+cardinality(p_open)<>target or cardinality(p_hand)=0 then return null;end if;
 if exists(select 1 from unnest(p_hand||p_open) x where x is null or x not between 4 and 47) or (select count(distinct x) from unnest(p_hand||p_open) x)<>target then return null;end if;
 foreach candidate in array p_hand loop
  rest:=array_remove(p_hand,candidate);outs:=0;strength:=0;
  for future in select v from generate_series(4,47) v where v<>p_dora and not v=any(p_hand||p_open||p_public) loop
   s:=jjack_private.score_hand(array_append(rest,future),p_mode,p_dora/4,p_open);
   if s->>'valid'='true' then outs:=outs+1;strength:=strength+(s->>'points')::int;end if;
  end loop;
  select coalesce(sum(case when x/4=y/4 then 3 when x/4<=9 and y/4<=9 and abs(x/4-y/4)=1 then 2 when x/4<=9 and y/4<=9 and abs(x/4-y/4)=2 then 1 else 0 end),0) into shape from unnest(rest) x cross join unnest(rest) y where x<y;
  select count(*) filter(where x/4=p_dora/4 or x/4=11 or (x/4<=9 and x%4=0)) into retain from unnest(rest) x;
  if (outs,strength,shape,retain)>(best_outs,best_strength,best_shape,best_retain) or ((outs,strength,shape,retain)=(best_outs,best_strength,best_shape,best_retain) and candidate>chosen) then
   chosen:=candidate;best_outs:=outs;best_strength:=strength;best_shape:=shape;best_retain:=retain;
  end if;
 end loop;
 return chosen;
end $fn$;

create function jjack_private.cpu_can_ron(p_hand integer[],p_mode text,p_dora integer,p_open integer[],p_last integer,p_discard_history integer[])
returns boolean language plpgsql immutable set search_path='' as $fn$
declare s jsonb;
begin
 if p_last is null or p_last not between 4 and 47 or p_dora is null or p_dora not between 4 and 47 or p_discard_history is null then return false;end if;
 if exists(select 1 from unnest(p_discard_history) t where t/4=p_last/4) then return false;end if;
 s:=jjack_private.score_hand(array_append(p_hand,p_last),p_mode,p_dora/4,p_open);
 return coalesce(s->>'valid'='true',false);
end $fn$;


create table jjack_private.match_series_ready (
 match_id uuid not null references jjack_private.match_series_state(match_id),
 hand_no integer not null check(hand_no between 1 and 20),
 seat integer not null check(seat between 1 and 5),
 confirmed_at timestamptz not null default now(),
 primary key(match_id,hand_no,seat)
);
alter table jjack_private.match_series_ready enable row level security;
create function jjack_private.series_confirm_next(p_account uuid,p_match uuid,p_revision bigint)
returns jsonb language plpgsql set search_path='' as $fn$
declare g jjack_private.matches%rowtype; st jjack_private.match_series_state%rowtype; own int; cnt int;
begin
 select * into strict g from jjack_private.matches where id=p_match for update;
 select * into strict st from jjack_private.match_series_state where match_id=p_match for update;
 if not jjack_private.account_eligible(p_account) then raise exception 'Invalid account';end if;
 select seat into strict own from jjack_private.match_players where match_id=p_match and account_id=p_account and acknowledged_at is null;
 if g.revision is distinct from p_revision or g.phase<>'ended' or g.rewards_settled_at is not null or st.hand_no>=st.hand_total then raise exception 'Invalid next hand confirmation';end if;
 if not exists(select 1 from jjack_private.match_series_hands where match_id=p_match and hand_no=st.hand_no and end_revision=g.revision) then raise exception 'Previous hand not recorded';end if;
 insert into jjack_private.match_series_ready(match_id,hand_no,seat) values(p_match,st.hand_no,own) on conflict do nothing;
 select count(*) into cnt from jjack_private.match_series_ready where match_id=p_match and hand_no=st.hand_no;
 if cnt=g.capacity then return jjack_private.series_next_hand(p_match,p_revision)||jsonb_build_object('advanced',true);end if;
 return jsonb_build_object('advanced',false,'ready',cnt,'total',g.capacity);
end $fn$;
revoke all on table jjack_private.match_series_state,jjack_private.match_series_hands,jjack_private.match_series_ready from public,anon,authenticated;
revoke execute on function jjack_private.series_init(uuid),jjack_private.series_record_hand(uuid,bigint),jjack_private.series_next_hand(uuid,bigint),jjack_private.series_finish_rules(uuid,integer,text,jsonb,integer),jjack_private.series_win_score(uuid,uuid,text),jjack_private.series_confirm_next(uuid,uuid,bigint),jjack_private.cpu_choose_discard(integer[],text,integer,integer[],integer[]),jjack_private.cpu_can_ron(integer[],text,integer,integer[],integer,integer[]) from public,anon,authenticated;
