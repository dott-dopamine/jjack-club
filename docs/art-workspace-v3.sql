create table jjack_private.item_art_history (
 item_id text not null references jjack_private.catalog(item_id), revision bigint not null, action text not null,
 actor_id uuid, created_at timestamptz not null default now(), draft jsonb,published jsonb, primary key(item_id,revision)
);
alter table jjack_private.item_art_history enable row level security;
revoke all on jjack_private.item_art_history from public,anon,authenticated;
grant select,insert on jjack_private.item_art_history to service_role;
insert into jjack_private.item_art_history(item_id,revision,action,created_at,draft,published)
select item_id,revision,'baseline',updated_at,draft,published from jjack_private.item_art;
CREATE OR REPLACE FUNCTION jjack_private.valid_art(p jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare layer jsonb; pos jsonb; j int; n numeric; v text; k text;
begin
 if p is null or jsonb_typeof(p)<>'object' or octet_length(p::text)>600000 then return false; end if;
 foreach k in array array['front','back'] loop
  layer:=p->k;
  if layer is null or layer='null'::jsonb then continue; end if;
  if layer is null or jsonb_typeof(layer)<>'object' then return false; end if;
  if layer ? 'enabled' and jsonb_typeof(layer->'enabled')<>'boolean' then return false; end if;
  v:=layer->>'image';
  if v is null or char_length(v)>280000 or v !~ '^data:image/(png|webp);base64,[A-Za-z0-9+/]+={0,2}$' then return false; end if;
  pos:=layer->'pos';
  if pos is null or jsonb_typeof(pos)<>'array' then return false; end if;
  if jsonb_array_length(pos)<>4 then return false; end if;
  for j in 0..3 loop
   if jsonb_typeof(pos->j)<>'number' then return false; end if;
   n:=(pos->>j)::numeric;
   if (j<2 and (n < -100 or n > 200)) or (j>=2 and (n<1 or n>300)) then return false; end if;
  end loop;
 end loop;
 return exists(select 1 from jsonb_each(p) e where e.key in ('front','back') and jsonb_typeof(e.value)='object' and coalesce(e.value->'enabled','true'::jsonb)='true'::jsonb);
end $function$;
CREATE OR REPLACE FUNCTION public.jjack_art_admin(p_actor uuid, p_action text, p_item text DEFAULT NULL::text, p_payload jsonb DEFAULT NULL::jsonb, p_revision bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c jjack_private.catalog%rowtype; a jjack_private.item_art%rowtype; v_name text; v_slot text; v_rarity text; v_price integer; h jjack_private.item_art_history%rowtype; restored jsonb;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_action='list' then return jsonb_build_object('ok',true,'items',coalesce((select jsonb_agg(jsonb_build_object('id',c1.item_id,'name',c1.name,'slot',c1.slot,'cost',c1.price,'rarity',c1.rarity,'sale_approved',c1.approved,'draft',a1.draft is not null,'published',a1.published is not null,'revision',coalesce(a1.revision,0)) order by c1.slot,c1.item_id) from jjack_private.catalog c1 left join jjack_private.item_art a1 on a1.item_id=c1.item_id),'[]'::jsonb)); end if;
 if p_item is null or p_item !~ '^[A-Za-z0-9_-]{1,64}$' then return jsonb_build_object('ok',false,'code','invalid'); end if;
 if p_action='create' then
  v_name:=btrim(p_payload->>'name'); v_slot:=p_payload->>'slot'; v_rarity:=p_payload->>'rarity';
  if coalesce(char_length(v_name),0) not between 1 and 80 or v_slot is null or v_slot not in ('hat','acc','clothes','bg') or v_rarity is null or v_rarity not in ('일반','희귀','영웅','전설') or coalesce(p_payload->>'price','') !~ '^[0-9]{1,7}$' then return jsonb_build_object('ok',false,'code','invalid'); end if;
  v_price:=(p_payload->>'price')::integer;
  if v_price not between 1 and 1000000 then return jsonb_build_object('ok',false,'code','invalid'); end if;
  insert into jjack_private.catalog(item_id,name,slot,price,rarity,approved) values(p_item,v_name,v_slot,v_price,v_rarity,false) on conflict do nothing;
  if not found then return jsonb_build_object('ok',false,'code','duplicate'); end if;
  insert into jjack_private.admin_audit(actor_id,action,detail) values(p_actor,'art_item_create',jsonb_build_object('item',p_item));
  return jsonb_build_object('ok',true);
 end if;
 select * into c from jjack_private.catalog where item_id=p_item for update;
 if not found or c.slot not in ('hat','acc','clothes','bg') then return jsonb_build_object('ok',false,'code','unsupported'); end if;
 if p_action='get' then
  select * into a from jjack_private.item_art where item_id=p_item;
  return jsonb_build_object('ok',true,'draft',a.draft,'published',a.published,'revision',coalesce(a.revision,0),'sale_approved',c.approved);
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
  if c.rarity not in ('일반','희귀') or jsonb_typeof(p_payload->'approved') is distinct from 'boolean' then return jsonb_build_object('ok',false,'code','invalid'); end if;
  select * into a from jjack_private.item_art where item_id=p_item;
  if p_revision is distinct from coalesce(a.revision,0) then return jsonb_build_object('ok',false,'code','conflict'); end if;
  if (p_payload->>'approved')::boolean and (a.draft is not null or (a.published is null and c.item_id not in ('sprout','straw','berry','mushroom','bow','scarf','glasses','pearl'))) then return jsonb_build_object('ok',false,'code','design_required'); end if;
  update jjack_private.catalog set approved=(p_payload->>'approved')::boolean,updated_at=now() where item_id=p_item;
  insert into jjack_private.admin_audit(actor_id,action,detail) values(p_actor,'art_sale',jsonb_build_object('item',p_item,'approved',(p_payload->>'approved')::boolean));
  return jsonb_build_object('ok',true,'sale_approved',(p_payload->>'approved')::boolean);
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
  update jjack_private.item_art set published=draft,draft=null,revision=revision+1,updated_at=now(),published_at=now() where item_id=p_item;
 end if;
 insert into jjack_private.item_art_history(item_id,revision,action,actor_id,draft,published)
 select item_id,revision,p_action,p_actor,draft,published from jjack_private.item_art where item_id=p_item;
 insert into jjack_private.admin_audit(actor_id,action,detail) values(p_actor,'art_'||p_action,jsonb_build_object('item',p_item,'revision',a.revision+1));
 return jsonb_build_object('ok',true,'revision',a.revision+1);
end $function$;
