-- Match-scoped transient emoji reactions; no revision, timer or economy mutation.

select pg_advisory_xact_lock(713501,91);
alter table jjack_private.match_players add column reaction_id integer check(reaction_id between 0 and 9), add column reaction_at timestamptz;
create function jjack_private.match_react(p_account uuid,p_match uuid,p_emoji integer) returns jsonb
language plpgsql set search_path='' as $fn$
declare g jjack_private.matches%rowtype; own jjack_private.match_players%rowtype; sent timestamptz;
begin
 if not jjack_private.account_eligible(p_account) or jjack_private.cpu_is_agent(p_account) then return jsonb_build_object('ok',false,'code','session_invalid');end if;
 if not exists(select 1 from jjack_private.rollout where singleton and member_access and match_access) then return jsonb_build_object('ok',false,'code','match_closed');end if;
 if p_emoji is null or p_emoji not between 0 and 9 then return jsonb_build_object('ok',false,'code','invalid');end if;
 perform pg_advisory_xact_lock(713501,91);
 select * into g from jjack_private.matches where id=p_match for update;
 if not found then return jsonb_build_object('ok',false,'code','not_participant');end if;
 select * into own from jjack_private.match_players where match_id=p_match and account_id=p_account and acknowledged_at is null for update;
 if not found then return jsonb_build_object('ok',false,'code','not_participant');end if;
 if g.phase='ended' and not jjack_private.series_is_intermission(p_match) then return jsonb_build_object('ok',false,'code','ended');end if;
 sent:=clock_timestamp();
 if own.reaction_at is not null and sent-own.reaction_at<interval '1.5 seconds' then return jsonb_build_object('ok',false,'code','reaction_cooldown');end if;
 update jjack_private.match_players set reaction_id=p_emoji,reaction_at=sent where match_id=p_match and account_id=p_account;
 return jsonb_build_object('ok',true,'reaction',jsonb_build_object('id',p_emoji,'until',sent+interval '4 seconds'),'server_time',sent);
end $fn$;
revoke all on function jjack_private.match_react(uuid,uuid,integer) from public,anon,authenticated;
do $migration$
declare olddef text; newdef text;
begin
 olddef:=pg_get_functiondef('public.jjack_match_portal(text,uuid,bigint,text,integer,integer[])'::regprocedure);
 newdef:=replace(olddef,$a$return jjack_private.online_match_action(aid,p_match,p_revision,p_action,p_tile,p_claim);$a$,$b$if p_action='react' then return jjack_private.match_react(aid,p_match,p_tile);end if;
 return jjack_private.online_match_action(aid,p_match,p_revision,p_action,p_tile,p_claim);$b$);
 if newdef=olddef then raise exception 'Portal mismatch';end if;
 execute newdef;
 olddef:=pg_get_functiondef('jjack_private.add_match_presence(uuid,jsonb)'::regprocedure);
 newdef:=replace(olddef,$a$else null end) order by p.seat)$a$,$b$else null end,'reaction',case when p.reaction_at>now()-interval '4 seconds' and p.reaction_id is not null then jsonb_build_object('id',p.reaction_id,'until',p.reaction_at+interval '4 seconds') else null end) order by p.seat)$b$);
 if newdef=olddef then raise exception 'Presence mismatch';end if;
 execute newdef;
end $migration$;
