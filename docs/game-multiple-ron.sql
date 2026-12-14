-- Production online series: all legal simultaneous ron claims, payment in turn order.

select pg_advisory_xact_lock(713501,91);
create function jjack_private.series_finish_all_ron(p_match uuid) returns void
language plpgsql set search_path='' as $fn$
declare g jjack_private.matches%rowtype; dealer int; w record; raw int; bonus int; finalpoints int; received int; winhand int[]; opened int[]; winners jsonb:='[]'::jsonb; one jsonb;
begin
 select * into strict g from jjack_private.matches where id=p_match for update;
 if g.phase<>'response' or g.last_tile is null or not exists(select 1 from jjack_private.match_series_state where match_id=p_match) then raise exception 'Invalid multi ron phase';end if;
 select dealer_seat into strict dealer from jjack_private.match_series_state where match_id=p_match;
 if (select count(*) from jjack_private.match_responses where match_id=p_match)<>g.capacity-1 then raise exception 'Incomplete responses';end if;
 for w in select r.seat,r.score from jjack_private.match_responses r where r.match_id=p_match and r.kind='ron' order by mod(r.seat-g.turn_seat+g.capacity,g.capacity) loop
  raw:=(w.score->>'points')::int;
  if w.seat=g.turn_seat or w.score->>'valid' is distinct from 'true' or raw is null or raw<=0 then raise exception 'Invalid ron response';end if;
  bonus:=case when w.seat=dealer then 2 else 0 end;finalpoints:=raw+bonus;
  select least(points,finalpoints) into strict received from jjack_private.match_players where match_id=p_match and seat=g.turn_seat;
  update jjack_private.match_players set points=points-received where match_id=p_match and seat=g.turn_seat;
  update jjack_private.match_players set points=points+received where match_id=p_match and seat=w.seat;
  select array_append(hand,g.last_tile),open_tiles into strict winhand,opened from jjack_private.match_players where match_id=p_match and seat=w.seat;
  one:=jsonb_build_object('winner',w.seat,'kind','ron','score',raw,'dealer_bonus',bonus,'points',finalpoints,'received',received,'parts',w.score->'parts','winning_hand',jjack_private.tiles_json(winhand),'open',jjack_private.tiles_json(opened));
  winners:=winners||jsonb_build_array(one);
 end loop;
 if jsonb_array_length(winners)<2 then raise exception 'Not multi ron';end if;
 -- Keep the existing single-result fields for older clients; winners contains every confirmed result.
 update jjack_private.matches set phase='ended',result=(winners->0)||jsonb_build_object('winners',winners,'discarder',g.turn_seat),drawn=null,last_tile=null,passed='{}',updated_at=now() where id=p_match;
end $fn$;
revoke all on function jjack_private.series_finish_all_ron(uuid) from public,anon,authenticated;
do $migration$
declare olddef text; newdef text;
begin
 olddef:=pg_get_functiondef('jjack_private.match_action_rules_dev(uuid,uuid,bigint,text,integer,integer[])'::regprocedure);
 newdef:=replace(olddef,$a$perform jjack_private.match_finish_rules_dev(p_match,chosen.seat,'ron',chosen.score,g.turn_seat);$a$,$b$if exists(select 1 from jjack_private.match_series_state where match_id=p_match) and (select count(*) from jjack_private.match_responses where match_id=p_match and kind='ron')>1 then
 perform jjack_private.series_finish_all_ron(p_match);
 else perform jjack_private.match_finish_rules_dev(p_match,chosen.seat,'ron',chosen.score,g.turn_seat);end if;$b$);
 if newdef=olddef then raise exception 'Resolver mismatch';end if;
 execute newdef;
 olddef:=pg_get_functiondef('jjack_private.series_settle(uuid)'::regprocedure);
 newdef:=replace(olddef,$a$select h.result into best from jjack_private.match_series_hands h where h.match_id=p_match and h.result->>'kind' in ('ron','tsumo') and (h.result->>'winner')::int=p.seat order by (h.result->>'score')::int desc,(h.result->>'dealer_bonus')::int desc,h.hand_no limit 1;$a$,$b$select w.result into best from jjack_private.match_series_hands h cross join lateral jsonb_array_elements(coalesce(h.result->'winners',jsonb_build_array(h.result))) w(result) where h.match_id=p_match and w.result->>'kind' in ('ron','tsumo') and (w.result->>'winner')::int=p.seat order by (w.result->>'score')::int desc,(w.result->>'dealer_bonus')::int desc,h.hand_no limit 1;$b$);
 if newdef=olddef then raise exception 'Series settlement mismatch';end if;
 execute newdef;
 olddef:=pg_get_functiondef('jjack_private.match_snapshot(uuid,uuid)'::regprocedure);
 newdef:=replace(olddef,$a$'tile',jjack_private.tile_json(e.tile)) order by e.revision$a$,$b$'tile',jjack_private.tile_json(e.tile))||case when e.kind='ron' and jsonb_typeof(coalesce((select h.result->'winners' from jjack_private.match_series_hands h where h.match_id=g.id and h.end_revision=e.revision),case when e.revision=g.revision then g.result->'winners' end))='array' then jsonb_build_object('winners',(select jsonb_agg(jsonb_build_object('seat',(w->>'winner')::int,'points',(w->>'points')::int,'received',(w->>'received')::int)) from jsonb_array_elements(coalesce((select h.result->'winners' from jjack_private.match_series_hands h where h.match_id=g.id and h.end_revision=e.revision),g.result->'winners')) w)) else '{}'::jsonb end order by e.revision$b$);
 if newdef=olddef then raise exception 'Snapshot mismatch';end if;
 execute newdef;
end $migration$;
