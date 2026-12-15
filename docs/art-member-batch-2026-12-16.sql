-- Member batch query: same session and visibility checks as the single-art RPC.
create function public.jjack_art_member_batch(p_token text,p_items text[])
returns jsonb language plpgsql stable security invoker set search_path='' as $f$
declare aid uuid; data jsonb;
begin
 if p_items is null or cardinality(p_items) not between 1 and 8 or exists(select 1 from unnest(p_items) i where i is null or i !~ '^[A-Za-z0-9_-]{1,64}$') then return jsonb_build_object('ok',false,'code','invalid');end if;
 if not exists(select 1 from jjack_private.rollout where singleton and member_access) then return jsonb_build_object('ok',false,'code','closed');end if;
 aid:=jjack_private.session_account(p_token);
 if aid is null then return jsonb_build_object('ok',false,'code','session_invalid');end if;
 select jsonb_object_agg(ids.item,a.published) into data
 from (select distinct i as item from unnest(p_items) i) ids
 left join jjack_private.catalog c on c.item_id=ids.item and (c.approved or c.rarity='특별' or exists(select 1 from jjack_private.inventory i where i.account_id=aid and i.item_id=c.item_id))
 left join jjack_private.item_art a on a.item_id=c.item_id;
 return jsonb_build_object('ok',true,'art',coalesce(data,'{}'::jsonb));
end $f$;
revoke all on function public.jjack_art_member_batch(text,text[]) from public,anon,authenticated,service_role;
grant execute on function public.jjack_art_member_batch(text,text[]) to service_role;
