create or replace function public.jjack_economy_admin(p_actor uuid,p_action text,p_payload jsonb default '{}'::jsonb) returns jsonb
language plpgsql set search_path='' as $fn$
declare c jjack_private.catalog%rowtype; cfg jjack_private.reward_settings%rowtype; v integer; expected integer; previous integer; k text; lo integer; hi integer; threshold integer;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_action='list' then
 return jsonb_build_object('ok',true,'items',(select coalesce(jsonb_agg(to_jsonb(x) order by x.rarity,x.slot,x.name),'[]'::jsonb) from (select item_id,name,slot,rarity,price,approved from jjack_private.catalog)x),'settings',(select to_jsonb(s)-'singleton' from jjack_private.reward_settings s where singleton),'tiers',(select coalesce(jsonb_agg(to_jsonb(t) order by t.min_score),'[]'::jsonb) from jjack_private.reward_tiers t),'history',(select coalesce(jsonb_agg(to_jsonb(a) order by a.created_at desc),'[]'::jsonb) from (select action,detail,created_at from jjack_private.admin_audit where action in ('economy_policy_migration','economy_price','economy_reward','economy_tier','economy_repeat_guard') order by created_at desc limit 40)a));
 end if;
 if p_action not in ('price','reward','tier') or jsonb_typeof(p_payload) is distinct from 'object' or coalesce(p_payload->>'value','') !~ '^[0-9]{1,7}$' or coalesce(p_payload->>'expected','') !~ '^[0-9]{1,7}$' then return jsonb_build_object('ok',false,'code','invalid');end if;
 v:=(p_payload->>'value')::integer;expected:=(p_payload->>'expected')::integer;k:=p_payload->>'key';
 if p_action='price' then
 select * into c from jjack_private.catalog where item_id=k for update;
 if not found then return jsonb_build_object('ok',false,'code','not_found');end if;
 lo:=case c.rarity when '일반' then 100 when '희귀' then 400 when '영웅' then 1000 when '전설' then 2500 end;
 hi:=case c.rarity when '일반' then 300 when '희귀' then 650 when '영웅' then 1500 when '전설' then 3500 end;
 if v not between lo and hi then return jsonb_build_object('ok',false,'code','range','min',lo,'max',hi);end if;
 previous:=c.price;
 if previous<>expected then return jsonb_build_object('ok',false,'code','changed','current',previous);end if;
 if previous=v then return jsonb_build_object('ok',true,'unchanged',true);end if;
 update jjack_private.catalog set price=v,updated_at=now() where item_id=k;
 elsif p_action='reward' then
 if k is null or k not in ('signup_seeds','online_completion','daily_first_win','practice_win','practice_daily_cap') or v>1000000 then return jsonb_build_object('ok',false,'code','invalid');end if;
 select * into strict cfg from jjack_private.reward_settings where singleton for update;
 previous:=(to_jsonb(cfg)->>k)::integer;
 if previous<>expected then return jsonb_build_object('ok',false,'code','changed','current',previous);end if;
 if previous=v then return jsonb_build_object('ok',true,'unchanged',true);end if;
 update jjack_private.reward_settings set signup_seeds=case when k='signup_seeds' then v else signup_seeds end,online_completion=case when k='online_completion' then v else online_completion end,daily_first_win=case when k='daily_first_win' then v else daily_first_win end,practice_win=case when k='practice_win' then v else practice_win end,practice_daily_cap=case when k='practice_daily_cap' then v else practice_daily_cap end where singleton;
 else
 if coalesce(k,'') !~ '^[0-9]{1,6}$' or v>1000000 then return jsonb_build_object('ok',false,'code','invalid');end if;
 threshold:=k::integer;
 select seeds into previous from jjack_private.reward_tiers where min_score=threshold for update;
 if not found then return jsonb_build_object('ok',false,'code','not_found');end if;
 if previous<>expected then return jsonb_build_object('ok',false,'code','changed','current',previous);end if;
 if previous=v then return jsonb_build_object('ok',true,'unchanged',true);end if;
 update jjack_private.reward_tiers set seeds=v where min_score=threshold;
 end if;
 insert into jjack_private.admin_audit(actor_id,action,detail) values(p_actor,'economy_'||p_action,jsonb_build_object('key',k,'before',previous,'after',v));
 return jsonb_build_object('ok',true,'before',previous,'after',v);
end $fn$;
revoke all on function public.jjack_economy_admin(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.jjack_economy_admin(uuid,text,jsonb) to service_role;