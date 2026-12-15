-- V3 opt-in new-design writer. Existing rows are not migrated, and legacy save remains unchanged.
create function jjack_private.art_v3_stored_valid(p jsonb)
returns boolean language plpgsql stable security invoker set search_path='' as $f$
declare a jsonb; files jsonb; used jsonb:='{}'; k text; layer jsonb; v_path text; n integer;
begin
 if p->'version' is distinct from '3'::jsonb then return jjack_private.valid_art(p); end if;
 a:=p->'art';files:=p->'files';
 if jsonb_typeof(a) is distinct from 'object' or jsonb_typeof(files) is distinct from 'object'
 or p->'legacy_valid' is distinct from 'true'::jsonb or coalesce(p->>'legacy_hash','') !~ '^[0-9a-f]{32}$' then return false; end if;
 foreach k in array array['front','back'] loop
  layer:=a->k;if layer is null or layer='null'::jsonb then continue; end if;
  if jsonb_typeof(layer) is distinct from 'object' or coalesce(layer->>'image','') !~ '^storage:[0-9a-f]{64}\.(png|webp)$' then return false;end if;
  v_path:=substr(layer->>'image',9);
  if coalesce(files->>v_path,'') !~ '^[0-9]{1,6}$' then return false;end if;
  n:=(files->>v_path)::int;
  if not exists(select 1 from jjack_private.art_storage_verified v join storage.objects o on o.bucket_id='jjack-art-private' and o.name=v.path where v.path=v_path and v.bytes=n and (o.metadata->>'size')::integer=n) then return false;end if;
  used:=used||jsonb_build_object(v_path,n);
 end loop;
 return used=files and used<>'{}'::jsonb;
end $f$;
revoke all on function jjack_private.art_v3_stored_valid(jsonb) from public,anon,authenticated;
grant execute on function jjack_private.art_v3_stored_valid(jsonb) to service_role;

create or replace function jjack_private.honor_art_hash(p_item text)
returns text language sql stable set search_path='' as $f$
 select case when a.published->'version'='3'::jsonb then a.published->>'legacy_hash' else md5(a.published::text) end
 from jjack_private.catalog c join jjack_private.item_art a using(item_id)
 where c.item_id=p_item and not c.approved and c.price=0 and c.rarity='특별' and c.item_id<>'newbie_sparrow_badge'
 and a.published_at is not null and jjack_private.art_v3_stored_valid(a.published)
$f$;

create function public.jjack_art_v3_write_ready(p_actor uuid,p_item text,p_revision bigint)
returns boolean language sql stable security invoker set search_path='' as $f$
 select exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner')
 and exists(select 1 from jjack_private.catalog c left join jjack_private.item_art a using(item_id)
 where c.item_id=p_item and c.slot in ('hat','acc','clothes','bg','color','eyes')
 and coalesce(a.revision,0)=p_revision
 and (a.draft is null or a.draft->'version'='3'::jsonb)
 and (a.published is null or a.published->'version'='3'::jsonb))
$f$;

-- Called ONLY by trusted server after authenticated full download + SHA-256 verification.
create function public.jjack_art_v3_register(p_actor uuid,p_path text,p_bytes integer)
returns boolean language plpgsql security invoker set search_path='' as $f$
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501';end if;
 if p_path is null or p_path !~ '^[0-9a-f]{64}\.(png|webp)$' or p_bytes is null or p_bytes not between 1 and 210000 then return false;end if;
 if not exists(select 1 from storage.objects where bucket_id='jjack-art-private' and name=p_path and (metadata->>'size')::integer=p_bytes) then return false;end if;
 insert into jjack_private.art_storage_verified(path,bytes) values(p_path,p_bytes)
 on conflict(path) do update set bytes=excluded.bytes,verified_at=now();
 return true;
end $f$;

create function public.jjack_art_v3_save(p_actor uuid,p_item text,p_payload jsonb,p_revision bigint)
returns jsonb language plpgsql security invoker set search_path='' as $f$
declare c jjack_private.catalog%rowtype; a jjack_private.item_art%rowtype; ref jsonb; rev bigint;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501';end if;
 select * into c from jjack_private.catalog where item_id=p_item for update;
 if not found or c.slot not in ('hat','acc','clothes','bg','color','eyes') then return jsonb_build_object('ok',false,'code','unsupported');end if;
 select * into a from jjack_private.item_art where item_id=p_item for update;
 if p_revision is distinct from coalesce(a.revision,0) then return jsonb_build_object('ok',false,'code','conflict');end if;
 if (a.draft is not null and a.draft->'version' is distinct from '3'::jsonb) or (a.published is not null and a.published->'version' is distinct from '3'::jsonb) then return jsonb_build_object('ok',false,'code','legacy_item');end if;
 if not jjack_private.valid_art(p_payload) or (c.slot='bg' and (coalesce(p_payload->'front'->'enabled','true'::jsonb)<>'true'::jsonb or (p_payload->'back' is not null and p_payload->'back'<>'null'::jsonb) or p_payload->'front'->'pos' is distinct from '[-5,-38,166,194]'::jsonb)) then return jsonb_build_object('ok',false,'code','invalid_art');end if;
 ref:=jjack_private.art_reference_v3_pack(p_payload);
 if not jjack_private.art_v3_stored_valid(ref) then raise exception 'image not verified';end if;
 rev:=coalesce(a.revision,0)+1;
 insert into jjack_private.item_art(item_id,draft,revision,updated_at) values(p_item,ref,rev,now())
 on conflict(item_id) do update set draft=excluded.draft,revision=excluded.revision,updated_at=excluded.updated_at;
 insert into jjack_private.item_art_history(item_id,revision,action,actor_id,draft,published)
 select item_id,revision,'save',p_actor,draft,published from jjack_private.item_art where item_id=p_item;
 insert into jjack_private.admin_audit(actor_id,action,detail) values(p_actor,'art_save',jsonb_build_object('item',p_item,'revision',rev));
 return jsonb_build_object('ok',true,'revision',rev,'storage_v3',true);
end $f$;
revoke all on function public.jjack_art_v3_write_ready(uuid,text,bigint),public.jjack_art_v3_register(uuid,text,integer),public.jjack_art_v3_save(uuid,text,jsonb,bigint) from public,anon,authenticated,service_role;
grant execute on function public.jjack_art_v3_write_ready(uuid,text,bigint),public.jjack_art_v3_register(uuid,text,integer),public.jjack_art_v3_save(uuid,text,jsonb,bigint) to service_role;

CREATE OR REPLACE FUNCTION public.jjack_art_admin(p_actor uuid, p_action text, p_item text DEFAULT NULL::text, p_payload jsonb DEFAULT NULL::jsonb, p_revision bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c jjack_private.catalog%rowtype; a jjack_private.item_art%rowtype; v_name text; v_slot text; v_rarity text; v_price integer; h jjack_private.item_art_history%rowtype; restored jsonb;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_action='list' then return jsonb_build_object('ok',true,'items',coalesce((select jsonb_agg(jsonb_build_object('id',c1.item_id,'name',c1.name,'slot',c1.slot,'cost',c1.price,'rarity',c1.rarity,'sale_approved',c1.approved,'auto_candidate',coalesce((select o.auto_enabled from jjack_private.drop_options o where o.item_id=c1.item_id),false),'draft',a1.draft is not null,'published',a1.published is not null,'revision',coalesce(a1.revision,0)) order by c1.slot,c1.item_id) from jjack_private.catalog c1 left join jjack_private.item_art a1 on a1.item_id=c1.item_id),'[]'::jsonb)); end if;
 if p_item is null or p_item !~ '^[A-Za-z0-9_-]{1,64}$' then return jsonb_build_object('ok',false,'code','invalid'); end if;
 if p_action='create' then
  v_name:=btrim(p_payload->>'name'); v_slot:=p_payload->>'slot'; v_rarity:=p_payload->>'rarity';
  if coalesce(char_length(v_name),0) not between 1 and 80 or v_slot is null or v_slot not in ('hat','acc','clothes','bg','color','eyes') or v_rarity is null or v_rarity not in ('일반','희귀','영웅','전설') or coalesce(p_payload->>'price','') !~ '^[0-9]{1,7}$' then return jsonb_build_object('ok',false,'code','invalid'); end if;
  v_price:=(p_payload->>'price')::integer;
  if v_price not between 1 and 1000000 then return jsonb_build_object('ok',false,'code','invalid'); end if;
  insert into jjack_private.catalog(item_id,name,slot,price,rarity,approved) values(p_item,v_name,v_slot,v_price,v_rarity,false) on conflict do nothing;
  if not found then return jsonb_build_object('ok',false,'code','duplicate'); end if;
  insert into jjack_private.admin_audit(actor_id,action,detail) values(p_actor,'art_item_create',jsonb_build_object('item',p_item));
  return jsonb_build_object('ok',true);
 end if;
 -- Match lock order used by drop_tick and drop administration.
 if p_action='sale' then perform 1 from jjack_private.drop_settings where singleton for update; end if;
 select * into c from jjack_private.catalog where item_id=p_item for update;
 if not found or c.slot not in ('hat','acc','clothes','bg','color','eyes') then return jsonb_build_object('ok',false,'code','unsupported'); end if;
 if p_action='get' then
  select * into a from jjack_private.item_art where item_id=p_item;
  return jsonb_build_object('ok',true,'draft',a.draft,'published',a.published,'revision',coalesce(a.revision,0),'sale_approved',c.approved,'auto_candidate',coalesce((select o.auto_enabled from jjack_private.drop_options o where o.item_id=p_item),false));
 end if;
 if p_action='history' then
  return jsonb_build_object('ok',true,'versions',coalesce((select jsonb_agg(v order by v.revision desc) from (select revision,action,created_at,draft is not null as has_draft,published is not null as has_published from jjack_private.item_art_history where item_id=p_item order by revision desc limit 50) v),'[]'::jsonb));
 end if;
 if p_action='history_get' then
  select * into h from jjack_private.item_art_history where item_id=p_item and revision=p_revision;
  if not found then return jsonb_build_object('ok',false,'code','not_found'); end if;
  return jsonb_build_object('ok',true,'draft',h.draft,'published',h.published,'revision',h.revision);
 end if;
 if p_action='sale' then
  if c.rarity not in ('일반','희귀','영웅','전설') or jsonb_typeof(p_payload->'approved') is distinct from 'boolean' then return jsonb_build_object('ok',false,'code','invalid'); end if;
  select * into a from jjack_private.item_art where item_id=p_item;
  if p_revision is distinct from coalesce(a.revision,0) then return jsonb_build_object('ok',false,'code','conflict'); end if;
  if (p_payload->>'approved')::boolean then
   if c.rarity in ('영웅','전설') then
    if a.draft is not null or (a.published is null and c.item_id not in ('cape','gold')) or (a.published is not null and not jjack_private.art_v3_stored_valid(a.published)) then return jsonb_build_object('ok',false,'code','design_required'); end if;
    if (c.rarity='영웅' and c.price not between 1000 and 1500) or (c.rarity='전설' and c.price not between 2500 and 3500) then return jsonb_build_object('ok',false,'code','range'); end if;
   elsif a.draft is not null or (a.published is null and c.item_id not in ('sprout','straw','berry','mushroom','bow','scarf','glasses','pearl')) then return jsonb_build_object('ok',false,'code','design_required'); end if;
  end if;
  update jjack_private.catalog set approved=(p_payload->>'approved')::boolean,updated_at=now() where item_id=p_item;
  if c.rarity in ('영웅','전설') then
   if (p_payload->>'approved')::boolean then
    insert into jjack_private.drop_options(item_id,auto_enabled,weight,quantity) values(p_item,true,1,1) on conflict(item_id) do update set auto_enabled=true;
   else
    update jjack_private.drop_options set auto_enabled=false where item_id=p_item;
    update jjack_private.drops set state='closed' where item_id=p_item and state='open';
   end if;
  end if;
  insert into jjack_private.admin_audit(actor_id,action,detail) values(p_actor,'art_sale',jsonb_build_object('item',p_item,'approved_before',c.approved,'approved',(p_payload->>'approved')::boolean,'auto_candidate',coalesce((select o.auto_enabled from jjack_private.drop_options o where o.item_id=p_item),false)));
  return jsonb_build_object('ok',true,'sale_approved',(p_payload->>'approved')::boolean,'auto_candidate',coalesce((select o.auto_enabled from jjack_private.drop_options o where o.item_id=p_item),false));
 end if;
 if p_action not in ('save','publish') then return jsonb_build_object('ok',false,'code','invalid'); end if;
 insert into jjack_private.item_art(item_id) values(p_item) on conflict do nothing;
 select * into strict a from jjack_private.item_art where item_id=p_item for update;
 if p_revision is distinct from a.revision then return jsonb_build_object('ok',false,'code','conflict'); end if;
 if p_action='save' then
  if not jjack_private.valid_art(p_payload) or (c.slot='bg' and (coalesce(p_payload->'front'->'enabled','true'::jsonb) <> 'true'::jsonb or (p_payload->'back' is not null and p_payload->'back' <> 'null'::jsonb) or p_payload->'front'->'pos' is distinct from '[-5,-38,166,194]'::jsonb)) then return jsonb_build_object('ok',false,'code','invalid_art'); end if;
  update jjack_private.item_art set draft=p_payload,revision=revision+1,updated_at=now() where item_id=p_item;
 else
  if a.draft is null then return jsonb_build_object('ok',false,'code','no_draft'); end if;
  if a.draft->'version'='3'::jsonb and not jjack_private.art_v3_stored_valid(a.draft) then return jsonb_build_object('ok',false,'code','invalid_art'); end if;
  update jjack_private.item_art set published=draft,draft=null,revision=revision+1,updated_at=now(),published_at=now() where item_id=p_item;
 end if;
 insert into jjack_private.item_art_history(item_id,revision,action,actor_id,draft,published)
 select item_id,revision,p_action,p_actor,draft,published from jjack_private.item_art where item_id=p_item;
 insert into jjack_private.admin_audit(actor_id,action,detail) values(p_actor,'art_'||p_action,jsonb_build_object('item',p_item,'revision',a.revision+1));
 return jsonb_build_object('ok',true,'revision',a.revision+1);
end $function$
;
