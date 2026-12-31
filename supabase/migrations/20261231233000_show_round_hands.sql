do $migration$
declare src text:=pg_get_functiondef('jjack_private.match_rules_snapshot(uuid,uuid)'::regprocedure);
needle text:='x||jsonb_build_object(''open'',jjack_private.tiles_json(p.open_tiles))';
begin
 if strpos(src,needle)=0 or strpos(src,'final_hand')<>0 then raise exception 'unexpected match snapshot';end if;
 execute replace(src,needle,needle||$patch$||case when g.phase='ended' and g.result->>'kind' in ('ron','tsumo','draw') then jsonb_build_object('final_hand',jjack_private.tiles_json(p.hand)) else '{}'::jsonb end$patch$);
end $migration$;