set local lock_timeout='1500ms';
do $change$
declare src text:=pg_get_functiondef('jjack_private.match_react(uuid,uuid,integer)'::regprocedure);
begin
 if strpos(src,'p_emoji not between 0 and 9 then')=0 then raise exception 'Unexpected match_react validation'; end if;
 alter table jjack_private.match_players drop constraint match_players_reaction_id_check,
 add constraint match_players_reaction_id_check check (reaction_id between 0 and 18);
 execute replace(src,'p_emoji not between 0 and 9 then','p_emoji not between 0 and 18 then');
end $change$;