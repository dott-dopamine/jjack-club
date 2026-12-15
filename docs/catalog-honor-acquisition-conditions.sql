-- Catalog response metadata only. Applied to existing Supabase project.
-- No changes to eligibility, grant, price, inventory or artwork.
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
 select coalesce(jsonb_agg(jsonb_build_object('id',c.item_id,'name',c.name,'slot',c.slot,'cost',c.price,'rarity',c.rarity,'available',c.approved and c.rarity in ('일반','희귀'),'special',c.rarity='특별','honor',EXISTS(SELECT 1 FROM jjack_private.honor_item_rules hr WHERE hr.item_id=c.item_id),'honor_rules',coalesce((select jsonb_agg(jsonb_build_object('period',hr.period,'category',hr.category) order by hr.period,hr.category) from jjack_private.honor_item_rules hr where hr.item_id=c.item_id and hr.enabled and hr.approved_art_hash=jjack_private.honor_art_hash(c.item_id)),'[]'::jsonb),'condition',case when c.item_id='newbie_sparrow_badge' then '온라인 대전 10회 정상 완료' end,'target',case when c.item_id='newbie_sparrow_badge' then 10 end,'progress',case when c.item_id='newbie_sparrow_badge' then least(10,jjack_private.special_online_count(aid)) end) order by c.slot,c.price,c.item_id),'[]'::jsonb) into data from jjack_private.catalog c where (c.approved and c.rarity in ('일반','희귀')) or (c.rarity='특별' and exists(select 1 from jjack_private.item_art a where a.item_id=c.item_id and a.published is not null) and (NOT EXISTS(SELECT 1 FROM jjack_private.honor_item_rules hr WHERE hr.item_id=c.item_id) OR EXISTS(SELECT 1 FROM jjack_private.honor_item_rules hr WHERE hr.item_id=c.item_id AND hr.enabled AND hr.approved_art_hash=jjack_private.honor_art_hash(c.item_id)))) or jjack_private.honor_has_wear_right(aid,c.item_id) or exists(select 1 from jjack_private.inventory i where i.account_id=aid and i.item_id=c.item_id);
 return jjack_private.economy_snapshot(aid)||jsonb_build_object('items',data);
 when 'buy' then return jjack_private.purchase_normal_quoted(aid,p_item,p_slot::integer);
 when 'equip' then return jjack_private.set_equipped(aid,p_slot,p_item);
 else return jsonb_build_object('ok',false,'code','invalid');
 end case;
end; $function$
