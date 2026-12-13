-- DEVELOPMENT PROTOTYPE ONLY. DO NOT APPLY TO PRODUCTION.
-- Round rotation core, tested in a rollback-only transaction. Not integrated with online RPC, settlement, UI or CPU seating.
-- Existing single-hand matches must remain unaffected. Before enabling: intermission/ack protocol, per-series result and reward policy, reconnect, series-specific result/record handling, migration guard and compatibility.

create table jjack_private.match_series_state_dev (
 match_id uuid primary key references jjack_private.matches(id),
 hand_no integer not null check(hand_no between 1 and 20),
 hand_total integer not null check(hand_total in (8,12,16,20)),
 dealer_seat integer not null check(dealer_seat between 1 and 5),
 hand_start_revision bigint not null check(hand_start_revision>=0),
 check(hand_no<=hand_total)
);

alter table jjack_private.match_series_state_dev enable row level security;

create table jjack_private.match_series_hands_dev (
 match_id uuid not null references jjack_private.match_series_state_dev(match_id),
 hand_no integer not null,
 dealer_seat integer not null,
 start_revision bigint not null,
 end_revision bigint not null,
 result jsonb not null,
 standings jsonb not null,
 finished_at timestamptz not null default now(),
 primary key(match_id,hand_no)
);

alter table jjack_private.match_series_hands_dev enable row level security;

create function jjack_private.series_init_dev(p_match uuid) returns jsonb
language plpgsql set search_path='' as $fn$
declare g jjack_private.matches%rowtype;
begin
 select * into strict g from jjack_private.matches where id=p_match for update;
 if g.phase<>'draw' or g.revision<>0 or g.rewards_settled_at is not null then raise exception 'Series must start from fresh match';end if;
 insert into jjack_private.match_series_state_dev(match_id,hand_no,hand_total,dealer_seat,hand_start_revision)
 values(p_match,1,g.capacity*4,g.turn_seat,g.revision) on conflict(match_id) do nothing;
 return jsonb_build_object('hand_no',1,'hand_total',g.capacity*4,'round',1,'dealer',g.turn_seat);
end $fn$;

create function jjack_private.series_record_hand_dev(p_match uuid,p_revision bigint) returns jsonb
language plpgsql set search_path='' as $fn$
declare g jjack_private.matches%rowtype; st jjack_private.match_series_state_dev%rowtype; standings jsonb; prior jjack_private.match_series_hands_dev%rowtype;
begin
 select * into strict g from jjack_private.matches where id=p_match for update;
 select * into strict st from jjack_private.match_series_state_dev where match_id=p_match for update;
 if g.revision is distinct from p_revision or g.phase<>'ended' or g.result->>'kind' not in ('draw','ron','tsumo') or g.rewards_settled_at is not null then raise exception 'Invalid hand completion';end if;
 if g.result->>'kind'='draw' and cardinality(g.wall)<>0 then raise exception 'Unverified draw';end if;
 select jsonb_agg(jsonb_build_object('seat',seat,'points',points,'rank',rank) order by seat) into standings from
 (select seat,points,dense_rank() over(order by points desc) rank from jjack_private.match_players where match_id=p_match) s;
 insert into jjack_private.match_series_hands_dev(match_id,hand_no,dealer_seat,start_revision,end_revision,result,standings)
 values(p_match,st.hand_no,st.dealer_seat,st.hand_start_revision,g.revision,g.result,standings)
 on conflict(match_id,hand_no) do nothing;
 select * into strict prior from jjack_private.match_series_hands_dev where match_id=p_match and hand_no=st.hand_no;
 if prior.end_revision<>g.revision then raise exception 'Hand revision conflict';end if;
 return jsonb_build_object('hand_no',st.hand_no,'hand_total',st.hand_total,'round',1+(st.hand_no-1)/g.capacity,'finished',st.hand_no=st.hand_total,'standings',prior.standings);
end $fn$;

create function jjack_private.series_next_hand_dev(p_match uuid,p_revision bigint) returns jsonb
language plpgsql set search_path='' as $fn$
declare g jjack_private.matches%rowtype; st jjack_private.match_series_state_dev%rowtype; deck integer[]; sz integer; nxt integer; nr bigint; s record;
begin
 select * into strict g from jjack_private.matches where id=p_match for update;
 select * into strict st from jjack_private.match_series_state_dev where match_id=p_match for update;
 if g.revision is distinct from p_revision or g.phase<>'ended' or g.rewards_settled_at is not null or st.hand_no>=st.hand_total then raise exception 'Invalid series advance';end if;
 if not exists(select 1 from jjack_private.match_series_hands_dev where match_id=p_match and hand_no=st.hand_no and end_revision=g.revision) then raise exception 'Previous hand not recorded';end if;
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
 update jjack_private.match_series_state_dev set hand_no=hand_no+1,dealer_seat=nxt,hand_start_revision=nr where match_id=p_match;
 insert into jjack_private.match_events(match_id,revision,kind,seat) values(p_match,nr,'shuffle',nxt);
 return jsonb_build_object('hand_no',st.hand_no+1,'hand_total',st.hand_total,'round',1+st.hand_no/g.capacity,'dealer',nxt,'revision',nr);
end $fn$;

CREATE OR REPLACE FUNCTION jjack_private.match_finish_rules_dev(p_match uuid, p_seat integer, p_kind text, p_score jsonb, p_loser integer DEFAULT NULL::integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare g jjack_private.matches%rowtype; dealer int; bonus int; raw int; finalpoints int; pay int; amount int; received int:=0; p record; winhand int[]; opened int[];
begin
 select * into strict g from jjack_private.matches where id=p_match for update;
 if g.phase='ended' then raise exception 'Match already ended';end if;
 select seat into strict dealer from jjack_private.match_events where match_id=p_match and revision=coalesce((select hand_start_revision from jjack_private.match_series_state_dev where match_id=p_match),0) and kind='shuffle';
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
 select * into g from jjack_private.matches where id=p_match;
 if not found then return null;end if;
 select * into own from jjack_private.match_players where match_id=p_match and account_id=p_account;
 if not found or own.win_locked then return null;end if;
 if p_type='tsumo' then
 if g.phase<>'discard' or g.turn_seat<>own.seat or g.drawn is null then return null;end if;
 s:=jjack_private.score_hand(own.hand,g.mode,g.dora/4,own.open_tiles);
 elsif p_type='ron' then
 if g.phase<>'response' or g.turn_seat=own.seat or own.seat=any(g.passed) or g.last_tile is null then return null;end if;
 if exists(select 1 from jjack_private.match_events where match_id=p_match and kind='discard' and seat=own.seat and tile/4=g.last_tile/4 and revision>=coalesce((select hand_start_revision from jjack_private.match_series_state_dev where match_id=p_match),0)) then return null;end if;
 s:=jjack_private.score_hand(array_append(own.hand,g.last_tile),g.mode,g.dora/4,own.open_tiles);
 else return null;end if;
 if s->>'valid'='true' then return s;end if;
 return null;
end $function$;

-- Regression fixture (use isolated transaction and roll back; do not run against live records):
-- DO $qa$\n-- declare ids uuid[]:='{}'; a uuid; rid uuid; mid uuid; i int; cap int; hand_no int; mode text; rv bigint; js jsonb; deck int[]; total int; sz int; hand_count int:=0; invalid_advance boolean;
-- begin
--  for i in 1..5 loop
--   insert into jjack_private.accounts(nickname,password_hash,status,is_test,test_login_name)
--   values('QA국진행'||i,'no-login','approved',true,'테스트-국진행QA'||i) returning id into a;
--   ids:=array_append(ids,a);
--  end loop;
--  foreach cap in array array[2,3,4,5] loop
--   mode:=case when cap=3 then 'small' when cap>=4 then 'large' else 'base' end;
--   sz:=case when mode='small' then 7 else 5 end;
--   insert into jjack_private.rooms(title,host_id,mode,capacity,assist,status) values('QA 국진행',ids[1],mode,cap,true,'closed') returning id into rid;
--   deck:=array(select x from generate_series(4,47) x);
--   insert into jjack_private.matches(room_id,mode,capacity,assist,wall,dora,turn_seat,phase)
--    values(rid,mode,cap,true,deck[2+cap*sz:44],deck[1],1,'draw') returning id into mid;
--   for i in 1..cap loop
--    insert into jjack_private.match_players(match_id,account_id,seat,hand,points) values(mid,ids[i],i,deck[2+(i-1)*sz:1+i*sz],case when i=1 then 0 when i=2 then 80 else 40 end);
--   end loop;
--   insert into jjack_private.match_events(match_id,revision,kind,seat) values(mid,0,'shuffle',1);
--   js:=jjack_private.series_init_dev(mid);
--   for hand_no in 1..cap*4 loop
--    if (js->>'dealer')::int<>1+mod(hand_no-1,cap) or (js->>'hand_no')::int<>hand_no or (js->>'round')::int<>1+(hand_no-1)/cap then raise exception 'Schedule mismatch % % %',cap,hand_no,js;end if;
--    select count(distinct x) into total from (select unnest(wall) x from jjack_private.matches where id=mid union all select dora from jjack_private.matches where id=mid union all select unnest(hand) from jjack_private.match_players where match_id=mid) q;
--    if total<>44 then raise exception 'Deck duplicate/missing % %',cap,hand_no;end if;
--    if exists(select 1 from jjack_private.match_players where match_id=mid and (cardinality(hand)<>sz or cardinality(discards)<>0 or cardinality(open_tiles)<>0 or win_locked or points<>case when seat=1 then 0 when seat=2 then 80 else 40 end)) then raise exception 'Reset or score changed % %',cap,hand_no;end if;
--    update jjack_private.match_players set discards=array[4],win_locked=true where match_id=mid and seat=1;
--    update jjack_private.matches set phase='ended',wall='{}',result='{"kind":"draw"}'::jsonb,revision=revision+1 where id=mid returning revision into rv;
--    insert into jjack_private.match_events(match_id,revision,kind,seat) values(mid,rv,'end',1);
--    js:=jjack_private.series_record_hand_dev(mid,rv);
--    if (js->>'finished')::boolean<>(hand_no=cap*4) then raise exception 'Early or late game end';end if;
--    perform jjack_private.series_record_hand_dev(mid,rv);
--    hand_count:=hand_count+1;
--    if hand_no<cap*4 then js:=jjack_private.series_next_hand_dev(mid,rv);
--    else
--     invalid_advance:=false;
--     begin perform jjack_private.series_next_hand_dev(mid,rv);exception when others then invalid_advance:=true;end;
--     if not invalid_advance then raise exception 'Advance after final';end if;
--    end if;
--   end loop;
--   if (select count(*) from jjack_private.match_series_hands_dev where match_id=mid)<>cap*4 then raise exception 'Duplicate or missing archived hand';end if;
--  end loop;
--  if hand_count<>56 then raise exception 'Wrong total';end if;
-- end
-- $qa$;
