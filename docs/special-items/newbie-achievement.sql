-- Dedicated non-sale special item representation. Existing regular grades unchanged.
alter table jjack_private.catalog drop constraint catalog_price_check, drop constraint catalog_rarity_check;
alter table jjack_private.catalog add constraint catalog_price_check check ((rarity='특별' and price=0 and not approved) or (rarity in ('일반','희귀','영웅','전설') and price between 1 and 1000000)), add constraint catalog_rarity_check check (rarity in ('일반','희귀','영웅','전설','특별'));

create function jjack_private.special_online_count(p_account uuid) returns bigint language sql stable set search_path='' as $fn$
 select count(distinct game_id) from jjack_private.game_results where account_id=p_account and kind='online' and outcome in ('win','loss','draw')
$fn$;
create function jjack_private.grant_special_achievements(p_account uuid) returns void language plpgsql set search_path='' as $fn$
begin
 if not jjack_private.account_eligible(p_account) then return; end if;
 if exists(select 1 from jjack_private.item_art where item_id='newbie_sparrow_badge' and published is not null) and jjack_private.special_online_count(p_account)>=10 then
 insert into jjack_private.inventory(account_id,item_id) values(p_account,'newbie_sparrow_badge') on conflict do nothing;
 end if;
end $fn$;
create function jjack_private.special_result_grant() returns trigger language plpgsql set search_path='' as $fn$
begin
 if new.kind='online' and new.outcome in ('win','loss','draw') then perform jjack_private.grant_special_achievements(new.account_id); end if; return new;
end $fn$;
create function jjack_private.special_publish_grant() returns trigger language plpgsql set search_path='' as $fn$
begin
 if new.item_id='newbie_sparrow_badge' and new.published is not null and old.published is null then
 perform jjack_private.grant_special_achievements(a.id) from jjack_private.accounts a where a.status='approved';
 end if; return new;
end $fn$;
revoke all on function jjack_private.special_online_count(uuid),jjack_private.grant_special_achievements(uuid),jjack_private.special_result_grant(),jjack_private.special_publish_grant() from public,anon,authenticated;
grant execute on function jjack_private.special_online_count(uuid),jjack_private.grant_special_achievements(uuid),jjack_private.special_result_grant(),jjack_private.special_publish_grant() to service_role;
create trigger jjack_special_result_grant after insert on jjack_private.game_results for each row execute function jjack_private.special_result_grant();
create trigger jjack_special_publish_grant after update of published on jjack_private.item_art for each row execute function jjack_private.special_publish_grant();

CREATE OR REPLACE FUNCTION public.jjack_economy_portal(p_action text, p_token text, p_item text DEFAULT NULL::text, p_slot text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare aid uuid; data jsonb;
begin
 if not exists(select 1 from jjack_private.rollout where singleton and member_access) then return jsonb_build_object('ok',false,'code','closed'); end if;
 aid:=jjack_private.session_account(p_token);
 if aid is null then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
 case p_action
 when 'catalog' then
 perform jjack_private.grant_special_achievements(aid);
 select coalesce(jsonb_agg(jsonb_build_object('id',c.item_id,'name',c.name,'slot',c.slot,'cost',c.price,'rarity',c.rarity,'available',c.approved and c.rarity in ('일반','희귀'),'special',c.rarity='특별','condition',case when c.item_id='newbie_sparrow_badge' then '온라인 대전 10회 정상 완료' end,'target',case when c.item_id='newbie_sparrow_badge' then 10 end,'progress',case when c.item_id='newbie_sparrow_badge' then least(10,jjack_private.special_online_count(aid)) end) order by c.slot,c.price,c.item_id),'[]'::jsonb) into data from jjack_private.catalog c where (c.approved and c.rarity in ('일반','희귀')) or (c.rarity='특별' and exists(select 1 from jjack_private.item_art a where a.item_id=c.item_id and a.published is not null)) or exists(select 1 from jjack_private.inventory i where i.account_id=aid and i.item_id=c.item_id);
 return jjack_private.economy_snapshot(aid)||jsonb_build_object('items',data);
 when 'buy' then return jjack_private.purchase_normal_quoted(aid,p_item,p_slot::integer);
 when 'equip' then return jjack_private.set_equipped(aid,p_slot,p_item);
 else return jsonb_build_object('ok',false,'code','invalid');
 end case;
end; $function$;
CREATE OR REPLACE FUNCTION public.jjack_art_member(p_token text, p_item text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare aid uuid; data jsonb;
begin
 if not exists(select 1 from jjack_private.rollout where singleton and member_access) then return jsonb_build_object('ok',false,'code','closed'); end if;
 aid:=jjack_private.session_account(p_token);
 if aid is null then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
 select a.published into data from jjack_private.item_art a join jjack_private.catalog c on c.item_id=a.item_id where a.item_id=p_item and (c.approved or c.rarity='특별' or exists(select 1 from jjack_private.inventory i where i.account_id=aid and i.item_id=c.item_id));
 return jsonb_build_object('ok',true,'art',data);
end $function$;
CREATE OR REPLACE FUNCTION public.jjack_economy_admin(p_actor uuid, p_action text, p_payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c jjack_private.catalog%rowtype; cfg jjack_private.reward_settings%rowtype; v integer; expected integer; previous integer; k text; lo integer; hi integer; threshold integer;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_action='list' then
 return jsonb_build_object('ok',true,'items',(select coalesce(jsonb_agg(to_jsonb(x) order by x.rarity,x.slot,x.name),'[]'::jsonb) from (select item_id,name,slot,rarity,price,approved from jjack_private.catalog where rarity<>'특별')x),'settings',(select to_jsonb(s)-'singleton' from jjack_private.reward_settings s where singleton),'tiers',(select coalesce(jsonb_agg(to_jsonb(t) order by t.min_score),'[]'::jsonb) from jjack_private.reward_tiers t),'history',(select coalesce(jsonb_agg(to_jsonb(a) order by a.created_at desc),'[]'::jsonb) from (select action,detail,created_at from jjack_private.admin_audit where action in ('economy_policy_migration','economy_price','economy_reward','economy_tier','economy_repeat_guard') order by created_at desc limit 40)a));
 end if;
 if p_action not in ('price','reward','tier') or jsonb_typeof(p_payload) is distinct from 'object' or coalesce(p_payload->>'value','') !~ '^[0-9]{1,7}$' or coalesce(p_payload->>'expected','') !~ '^[0-9]{1,7}$' then return jsonb_build_object('ok',false,'code','invalid');end if;
 v:=(p_payload->>'value')::integer;expected:=(p_payload->>'expected')::integer;k:=p_payload->>'key';
 if p_action='price' then
 select * into c from jjack_private.catalog where item_id=k for update;
 if not found or c.rarity='특별' then return jsonb_build_object('ok',false,'code','not_found');end if;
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
end $function$;
CREATE OR REPLACE FUNCTION jjack_private.refresh_missions(p_account uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 with g as (select * from jjack_private.game_results where account_id=p_account),
 owned as (select c.* from jjack_private.inventory i join jjack_private.catalog c using(item_id) where i.account_id=p_account),
 runs as (select outcome, sum(case when outcome='win' then 0 else 1 end) over(order by finished_at,game_id) as grp from g),
 metrics as (
 select m.mission_id,m.target,
 case
 when m.mission_id ~ '^play[0-9]+$' then (select count(distinct game_id) from g where kind='online' and outcome in ('win','loss','draw'))
 when m.mission_id ~ '^win[0-9]+$' then (select count(*) from g where outcome='win')
 when m.mission_id ~ '^streak[0-9]+$' then (select coalesce(max(n),0) from (select count(*) n from runs where outcome='win' group by grp) x)
 when m.mission_id ~ '^(론|쯔모)[0-9]+$' then (select count(*) from g where outcome='win' and win_type=regexp_replace(m.mission_id,'[0-9]+$',''))
 when m.mission_id ~ '^(base|small|large)win[0-9]+$' then (select count(*) from g where outcome='win' and mode=split_part(m.mission_id,'win',1))
 when m.mission_id='allmodes' then (select count(distinct mode) from g)
 when m.mission_id='allwins' then (select count(distinct mode) from g where outcome='win')
 when m.mission_id='noassist' then (select count(*) from g where outcome='win' and not assist)
 when m.mission_id ~ '^score[0-9]+$' then (select coalesce(max(score+dealer_bonus),0) from g where outcome='win')
 when m.mission_id like 'yaku-%' then (select count(*) from g where outcome='win' and substring(m.mission_id from 6)=any(parts))
 when m.mission_id='chi' then (select count(*) from g where chi>0)
 when m.mission_id='pon' then (select count(*) from g where pon>0)
 when m.mission_id ~ '^owned[0-9]+$' then (select count(*) from owned)
 when m.mission_id like 'slot-%' then (select count(*) from owned where slot=substring(m.mission_id from 6))
 when m.mission_id='allslots' then (select count(distinct slot) from owned)
 when m.mission_id in ('look4','look6') then coalesce((select peak from jjack_private.look_peak where account_id=p_account),0)
 when m.mission_id in ('rare1','rare3') then (select count(*) from owned where rarity in ('희귀','영웅','전설'))
 when m.mission_id='legend' then (select count(*) from owned where rarity='전설')
 else 0 end as progress
 from jjack_private.mission_catalog m
 )
 insert into jjack_private.mission_progress(account_id,mission_id,progress,completed_at)
 select p_account,mission_id,progress,case when progress>=target then now() else null end from metrics
 on conflict(account_id,mission_id) do update set progress=greatest(jjack_private.mission_progress.progress,excluded.progress),completed_at=coalesce(jjack_private.mission_progress.completed_at,excluded.completed_at);
end $function$;

insert into jjack_private.catalog(item_id,name,slot,price,rarity,approved) values('newbie_sparrow_badge','새내기 참새 배지','acc',0,'특별',false);
insert into jjack_private.item_art(item_id,draft,revision) values('newbie_sparrow_badge','{"front":{"image":"data:image/webp;base64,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","pos":[84,97,22,22.28],"enabled":true},"back":null}'::jsonb,1);
insert into jjack_private.item_art_history(item_id,revision,action,draft,published) select item_id,revision,'save',draft,published from jjack_private.item_art where item_id='newbie_sparrow_badge';
do $check$ begin if not jjack_private.valid_art((select draft from jjack_private.item_art where item_id='newbie_sparrow_badge')) then raise exception 'Invalid source art'; end if; end $check$;
