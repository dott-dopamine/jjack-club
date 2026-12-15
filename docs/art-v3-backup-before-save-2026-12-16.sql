create function jjack_private.art_v3_backup_ready(p_ref jsonb)
returns boolean language plpgsql stable security invoker set search_path='' as $f$
begin
 if p_ref->'version' is distinct from '3'::jsonb or jsonb_typeof(p_ref->'files') is distinct from 'object' or p_ref->'files'='{}'::jsonb then return false;end if;
 return not exists(
 select 1 from jsonb_each(p_ref->'files') f
 left join jjack_private.art_backup_verified b on b.path=f.key and to_jsonb(b.bytes)=f.value
 left join storage.objects o on o.bucket_id='jjack-art-backup-private' and o.name=f.key and to_jsonb((o.metadata->>'size')::integer)=f.value
 where b.path is null or o.id is null or b.verified_at<now()-interval '7 days'
 );
end $f$;
revoke all on function jjack_private.art_v3_backup_ready(jsonb) from public,anon,authenticated;
grant execute on function jjack_private.art_v3_backup_ready(jsonb) to service_role;
-- Only the trusted owner-authenticated Edge writer calls this after reading both full objects.
create function public.jjack_art_v3_register_backup(p_actor uuid,p_path text,p_bytes integer)
returns boolean language plpgsql security invoker set search_path='' as $f$
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501';end if;
 if p_path is null or p_path !~ '^[0-9a-f]{64}\.(png|webp)$' or p_bytes is null or p_bytes not between 1 and 210000 then return false;end if;
 if not exists(select 1 from jjack_private.art_storage_verified v join storage.objects o on o.bucket_id='jjack-art-private' and o.name=v.path join storage.objects b on b.bucket_id='jjack-art-backup-private' and b.name=v.path where v.path=p_path and v.bytes=p_bytes and (o.metadata->>'size')::integer=p_bytes and (b.metadata->>'size')::integer=p_bytes) then return false;end if;
 insert into jjack_private.art_backup_verified(path,bytes) values(p_path,p_bytes) on conflict(path) do update set bytes=excluded.bytes,verified_at=now();
 return true;
end $f$;
revoke all on function public.jjack_art_v3_register_backup(uuid,text,integer) from public,anon,authenticated,service_role;
grant execute on function public.jjack_art_v3_register_backup(uuid,text,integer) to service_role;

CREATE OR REPLACE FUNCTION public.jjack_art_v3_save(p_actor uuid, p_item text, p_payload jsonb, p_revision bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c jjack_private.catalog%rowtype; a jjack_private.item_art%rowtype; ref jsonb; rev bigint;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501';end if;
 select * into c from jjack_private.catalog where item_id=p_item for update;
 if not found or c.slot not in ('hat','acc','clothes','bg','color','eyes') then return jsonb_build_object('ok',false,'code','unsupported');end if;
 select * into a from jjack_private.item_art where item_id=p_item for update;
 if p_revision is distinct from coalesce(a.revision,0) then return jsonb_build_object('ok',false,'code','conflict');end if;
 if (a.draft is not null and a.draft->'version' is distinct from '3'::jsonb) or (a.published is not null and a.published->'version' is distinct from '3'::jsonb) then return jsonb_build_object('ok',false,'code','legacy_item');end if;
 if p_payload->'version'='3'::jsonb or not jjack_private.valid_art(p_payload) or (c.slot='bg' and (coalesce(p_payload->'front'->'enabled','true'::jsonb)<>'true'::jsonb or (p_payload->'back' is not null and p_payload->'back'<>'null'::jsonb) or p_payload->'front'->'pos' is distinct from '[-5,-38,166,194]'::jsonb)) then return jsonb_build_object('ok',false,'code','invalid_art');end if;
 ref:=jjack_private.art_reference_v3_pack(p_payload);
 if not jjack_private.art_v3_stored_valid(ref) then raise exception 'image not verified';end if;
 if not jjack_private.art_v3_backup_ready(ref) then return jsonb_build_object('ok',false,'code','backup_required');end if;
 rev:=coalesce(a.revision,0)+1;
 insert into jjack_private.item_art(item_id,draft,revision,updated_at) values(p_item,ref,rev,now())
 on conflict(item_id) do update set draft=excluded.draft,revision=excluded.revision,updated_at=excluded.updated_at;
 insert into jjack_private.item_art_history(item_id,revision,action,actor_id,draft,published)
 select item_id,revision,'save',p_actor,draft,published from jjack_private.item_art where item_id=p_item;
 insert into jjack_private.admin_audit(actor_id,action,detail) values(p_actor,'art_save',jsonb_build_object('item',p_item,'revision',rev));
 return jsonb_build_object('ok',true,'revision',rev,'storage_v3',true);
end $function$
;
