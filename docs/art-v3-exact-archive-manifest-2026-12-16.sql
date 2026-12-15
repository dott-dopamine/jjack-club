-- Preserve the exact PostgreSQL JSONB textual representation through JavaScript.
-- Existing backups and legacy hashes remain immutable.
create function public.jjack_art_backup_manifest_text(p_token text)
returns text language sql stable security invoker set search_path='' as $f$
 select public.jjack_art_backup_manifest(p_token)::text
$f$;
create function public.jjack_art_backup_verify_text_batch(p_token text,p_manifest text,p_indices integer[],p_images jsonb)
returns jsonb language plpgsql stable security invoker set search_path='' as $f$
declare m jsonb; refs jsonb;
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' or not exists(select 1 from jjack_private.art_backup_worker where expires_at>now() and token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex')) then raise exception 'not authorized' using errcode='42501';end if;
 if p_manifest is null or octet_length(p_manifest)>1500000 or p_indices is null or cardinality(p_indices) not between 1 and 12 or exists(select 1 from unnest(p_indices) n where n is null or n<0 or n>=2000) then raise exception 'invalid batch';end if;
 m:=p_manifest::jsonb;
 if m->>'format' is distinct from 'jjack-art-backup-v3' or jsonb_typeof(m->'current') is distinct from 'array' or jsonb_typeof(m->'history') is distinct from 'array' then raise exception 'invalid manifest';end if;
 with numbered as (
  select row_number() over(order by e.ordinality,x.part)-1 as idx,x.ref
  from jsonb_array_elements((m->'current')||(m->'history')) with ordinality e(row_data,ordinality)
  cross join lateral (values(1,e.row_data->'draft'),(2,e.row_data->'published')) x(part,ref)
  where x.ref is not null and x.ref<>'null'::jsonb
 )
 select jsonb_agg(ref order by idx) into refs from numbered where idx=any(p_indices);
 if coalesce(jsonb_array_length(refs),0)<>cardinality(p_indices) then raise exception 'missing reference';end if;
 return public.jjack_art_backup_verify_batch(p_token,refs,p_images);
end $f$;
create function public.jjack_art_backup_compare_text(p_token text,p_manifest text)
returns boolean language plpgsql stable security invoker set search_path='' as $f$
declare live jsonb; m jsonb;
begin
 if p_manifest is null or octet_length(p_manifest)>1500000 then return false;end if;
 live:=public.jjack_art_backup_manifest(p_token);m:=p_manifest::jsonb;
 -- Compare textual JSONB to preserve numeric precision and representation.
 return (live->'current')::text=(m->'current')::text and (live->'history')::text=(m->'history')::text and (live->'files')::text=(m->'files')::text;
end $f$;
revoke all on function public.jjack_art_backup_manifest_text(text),public.jjack_art_backup_verify_text_batch(text,text,integer[],jsonb),public.jjack_art_backup_compare_text(text,text) from public,anon,authenticated,service_role;
grant execute on function public.jjack_art_backup_manifest_text(text),public.jjack_art_backup_verify_text_batch(text,text,integer[],jsonb),public.jjack_art_backup_compare_text(text,text) to service_role;
