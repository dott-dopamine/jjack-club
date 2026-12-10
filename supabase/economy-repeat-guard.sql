create or replace function jjack_private.repeat_completion_allowed(p_match uuid) returns boolean
language sql stable set search_path='' as $fn$
 select not exists (
 select 1 from jjack_private.matches current_match
 where current_match.id=p_match
 and now()-current_match.created_at < interval '45 seconds'
 and (
 select count(*) from jjack_private.matches prior
 where prior.id<>current_match.id and prior.capacity=current_match.capacity
 and prior.rewards_settled_at >= now()-interval '10 minutes'
 and prior.rewards_settled_at-prior.created_at < interval '45 seconds'
 and array(select p.account_id from jjack_private.match_players p where p.match_id=prior.id order by p.account_id)=array(select p.account_id from jjack_private.match_players p where p.match_id=current_match.id order by p.account_id)
 )>=5
 )
$fn$;
revoke all on function jjack_private.repeat_completion_allowed(uuid) from public,anon,authenticated;
grant execute on function jjack_private.repeat_completion_allowed(uuid) to service_role;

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
 if not exists(select 1 from jjack_private.game_results where account_id=p_account and kind='online' and outcome='win' and reward_day=today) then total:=total+cfg.daily_first_win; end if;
 end if;
 end if;
 insert into jjack_private.game_results(game_id,account_id,kind,mode,outcome,win_type,score,dealer_bonus,assist,parts,chi,pon,reward_day,reward) values(p_game,p_account,p_kind,p_mode,p_outcome,p_type,p_score,p_dealer,p_assist,coalesce(p_parts,'{}'),p_chi,p_pon,today,total);
 if total>0 then
 insert into jjack_private.seed_ledger(account_id,event_key,amount,reason) values(p_account,'game:'||p_game::text,total,'검증된 게임 보상');
 update jjack_private.wallets set balance=balance+total,updated_at=now() where account_id=p_account;
 end if;
 return jsonb_build_object('ok',true,'reward',total);
end $function$;