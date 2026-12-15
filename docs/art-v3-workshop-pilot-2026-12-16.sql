-- Owner-only rollback pilot for a new, unsold, unedited ordinary catalogue item.
-- The image must already have passed authenticated Storage upload/readback and registration.
-- Actual compact save, publish, and history RPCs execute inside a subtransaction that rolls back.
create function public.jjack_art_v3_test_save(p_actor uuid,p_item text,p_payload jsonb,p_revision bigint)
returns jsonb language plpgsql security invoker set search_path='' as $f$
declare c jjack_private.catalog%rowtype; a jjack_private.item_art%rowtype; r jsonb; ref jsonb; restored jsonb; imgs jsonb:='{}'; k text; path text; result jsonb;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501';end if;
 select * into c from jjack_private.catalog where item_id=p_item for update;
 if not found or c.approved or c.rarity not in ('일반','희귀','영웅','전설') then return jsonb_build_object('ok',false,'code','pilot_item_required');end if;
 select * into a from jjack_private.item_art where item_id=p_item for update;
 if p_revision is distinct from 0 or coalesce(a.revision,0)<>0 or a.draft is not null or a.published is not null or exists(select 1 from jjack_private.item_art_history where item_id=p_item) then
  return jsonb_build_object('ok',false,'code','pilot_item_required');
 end if;
 r:=public.jjack_art_v3_preflight(p_actor,p_item,p_payload,p_revision);
 if r->>'ok' is distinct from 'true' then return r;end if;
 begin
  r:=public.jjack_art_v3_save(p_actor,p_item,p_payload,0);
  if r->>'ok' is distinct from 'true' or r->>'storage_v3' is distinct from 'true' then raise exception 'pilot save failed';end if;
  r:=public.jjack_art_admin(p_actor,'get',p_item,null,null);ref:=r->'draft';
  if ref->'version' is distinct from '3'::jsonb or r->>'revision' is distinct from '1' then raise exception 'pilot get failed';end if;
  foreach k in array array['front','back'] loop
   if ref#>>array['art',k,'image'] is null then continue;end if;
   path:=substr(ref#>>array['art',k,'image'],9);
   imgs:=imgs||jsonb_build_object(path,p_payload#>>array[k,'image']);
  end loop;
  restored:=jjack_private.art_reference_v3_unpack(ref,imgs);
  if restored is distinct from p_payload then raise exception 'pilot restore failed';end if;
  r:=public.jjack_art_admin(p_actor,'publish',p_item,null,1);
  if r->>'ok' is distinct from 'true' or r->>'revision' is distinct from '2' then raise exception 'pilot publish failed';end if;
  r:=public.jjack_art_admin(p_actor,'history_get',p_item,null,2);
  if r->'published' is distinct from ref or r->'draft' is distinct from 'null'::jsonb then raise exception 'pilot history failed';end if;
  if exists(select 1 from jjack_private.item_art_history where item_id=p_item and (draft::text like '%data:image/%' or published::text like '%data:image/%')) then raise exception 'pilot raw data stored';end if;
  result:=jsonb_build_object('ok',true,'pilot',true,'rolled_back',true,'saved',true,'published',true,'history_verified',true,'original_bytes',octet_length(p_payload::text),'reference_bytes',octet_length(ref::text));
  raise exception using errcode='PZ001',message='pilot rollback';
 exception when sqlstate 'PZ001' then null;
 end;
 if result is null or exists(select 1 from jjack_private.item_art where item_id=p_item and (revision<>0 or draft is not null or published is not null)) or exists(select 1 from jjack_private.item_art_history where item_id=p_item) then raise exception 'pilot rollback failed';end if;
 return result;
end $f$;
revoke all on function public.jjack_art_v3_test_save(uuid,text,jsonb,bigint) from public,anon,authenticated,service_role;
grant execute on function public.jjack_art_v3_test_save(uuid,text,jsonb,bigint) to service_role;
-- Read-only gate used BEFORE any pilot upload, rechecked under lock by the test RPC.
create function public.jjack_art_v3_test_ready(p_actor uuid,p_item text,p_revision bigint)
returns boolean language sql stable security invoker set search_path='' as $f$
 select exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner')
 and p_revision=0
 and exists(select 1 from jjack_private.catalog c left join jjack_private.item_art a using(item_id)
 where c.item_id=p_item and not c.approved and c.rarity in ('일반','희귀','영웅','전설')
 and c.slot in ('hat','acc','clothes','bg','color','eyes') and coalesce(a.revision,0)=0 and a.draft is null and a.published is null
 and not exists(select 1 from jjack_private.item_art_history h where h.item_id=c.item_id))
$f$;
revoke all on function public.jjack_art_v3_test_ready(uuid,text,bigint) from public,anon,authenticated,service_role;
grant execute on function public.jjack_art_v3_test_ready(uuid,text,bigint) to service_role;
