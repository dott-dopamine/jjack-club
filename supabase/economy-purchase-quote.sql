CREATE OR REPLACE FUNCTION jjack_private.purchase_normal_quoted(p_account uuid, p_item text, p_expected integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare b bigint; product jjack_private.catalog%rowtype;
begin
 if not jjack_private.account_eligible(p_account) then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
 select balance into b from jjack_private.wallets where account_id=p_account for update;
 if not found then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
 select * into product from jjack_private.catalog where item_id=p_item for share;
 if not found or not product.approved or product.rarity not in ('일반','희귀') then return jsonb_build_object('ok',false,'code','not_for_sale'); end if;
 if p_expected is distinct from product.price then return jsonb_build_object('ok',false,'code','price_changed','current',product.price); end if;
 if exists(select 1 from jjack_private.inventory where account_id=p_account and item_id=p_item) then return jjack_private.economy_snapshot(p_account)||jsonb_build_object('already_owned',true); end if;
 if b<product.price then return jsonb_build_object('ok',false,'code','insufficient'); end if;
 insert into jjack_private.inventory(account_id,item_id) values(p_account,p_item);
 update jjack_private.wallets set balance=balance-product.price,updated_at=now() where account_id=p_account;
 insert into jjack_private.seed_ledger(account_id,event_key,amount,reason) values(p_account,'purchase:'||p_item,-product.price,'상품 구매');
 return jjack_private.economy_snapshot(p_account);
end; $function$;

revoke all on function jjack_private.purchase_normal_quoted(uuid,text,integer) from public,anon,authenticated; grant execute on function jjack_private.purchase_normal_quoted(uuid,text,integer) to service_role;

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
 select coalesce(jsonb_agg(jsonb_build_object('id',c.item_id,'name',c.name,'slot',c.slot,'cost',c.price,'rarity',c.rarity,'available',c.approved and c.rarity in ('일반','희귀')) order by c.slot,c.price,c.item_id),'[]'::jsonb) into data from jjack_private.catalog c where (c.approved and c.rarity in ('일반','희귀')) or exists(select 1 from jjack_private.inventory i where i.account_id=aid and i.item_id=c.item_id);
 return jjack_private.economy_snapshot(aid)||jsonb_build_object('items',data);
 when 'buy' then return jjack_private.purchase_normal_quoted(aid,p_item,p_slot::integer);
 when 'equip' then return jjack_private.set_equipped(aid,p_slot,p_item);
 else return jsonb_build_object('ok',false,'code','invalid');
 end case;
end; $function$;