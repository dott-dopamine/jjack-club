CREATE OR REPLACE FUNCTION jjack_private.match_snapshot(p_account uuid, p_match uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare g jjack_private.matches%rowtype; own jjack_private.match_players%rowtype;
begin
 if not jjack_private.account_eligible(p_account) then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
 select * into own from jjack_private.match_players where match_id=p_match and account_id=p_account;
 if not found then return jsonb_build_object('ok',false,'code','not_participant'); end if;
 select * into strict g from jjack_private.matches where id=p_match;
 return jsonb_build_object('ok',true,'match',jsonb_build_object('id',g.id,'mode',g.mode,'assist',g.assist,'phase',g.phase,'revision',g.revision,'turn',g.turn_seat,'self',own.seat,'wall_count',cardinality(g.wall),'dora',jjack_private.tile_json(g.dora),'hand',jjack_private.tiles_json(own.hand),'drawn',case when g.turn_seat=own.seat then g.drawn else null end,'last',jjack_private.tile_json(g.last_tile),'can_pass',g.phase='response' and own.seat<>g.turn_seat and not own.seat=any(g.passed),'players',(select jsonb_agg(jsonb_build_object('seat',p.seat,'nickname',a.nickname,'count',cardinality(p.hand),'discards',jjack_private.tiles_json(p.discards),'points',p.points,'response_state',case when g.phase<>'response' then null when p.seat=g.turn_seat then 'discarder' when p.seat=any(g.passed) then 'done' else 'waiting' end,'look',coalesce(ap.equipped,'{}'::jsonb)) order by p.seat) from jjack_private.match_players p join jjack_private.accounts a on a.id=p.account_id left join jjack_private.appearance ap on ap.account_id=p.account_id where p.match_id=g.id),'events',(select coalesce(jsonb_agg(jsonb_build_object('revision',e.revision,'kind',e.kind,'seat',e.seat,'tile',jjack_private.tile_json(e.tile)) order by e.revision),'[]'::jsonb) from (select * from jjack_private.match_events where match_id=g.id order by revision desc limit 20) e)));
end $function$;
