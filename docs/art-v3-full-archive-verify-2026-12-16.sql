-- Verify a restored archive in bounded batches; never write catalogue or art rows.
create function public.jjack_art_backup_verify_batch(p_token text,p_refs jsonb,p_images jsonb)
returns jsonb language plpgsql stable security invoker set search_path='' as $f$
declare ref jsonb; restored jsonb; checked integer:=0; original_bytes bigint:=0; compact_bytes bigint:=0;
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' or not exists(select 1 from jjack_private.art_backup_worker where expires_at>now() and token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex')) then raise exception 'not authorized' using errcode='42501';end if;
 if jsonb_typeof(p_refs) is distinct from 'array' or jsonb_array_length(p_refs) not between 1 and 12 or jsonb_typeof(p_images) is distinct from 'object' or octet_length(p_images::text)>1600000 or octet_length(p_refs::text)>120000 then raise exception 'invalid batch';end if;
 for ref in select value from jsonb_array_elements(p_refs) loop
  restored:=jjack_private.art_reference_v3_unpack(ref,p_images);
  if restored is null then raise exception 'restore failed';end if;
  checked:=checked+1;original_bytes:=original_bytes+octet_length(restored::text);compact_bytes:=compact_bytes+octet_length(ref::text);
 end loop;
 return jsonb_build_object('ok',true,'checked',checked,'original_bytes',original_bytes,'compact_bytes',compact_bytes);
end $f$;
revoke all on function public.jjack_art_backup_verify_batch(text,jsonb,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.jjack_art_backup_verify_batch(text,jsonb,jsonb) to service_role;
create function jjack_private.art_backup_verify_archive_enqueue(p_path text)
returns bigint language plpgsql security invoker set search_path='' as $f$
declare v_token text;
begin
 if p_path is null or p_path !~ '^art-v3-[0-9a-f]{64}\.tar\.gz$' or not exists(select 1 from storage.objects where bucket_id='jjack-art-export-private' and name=p_path) then raise exception 'invalid archive';end if;
 if not pg_try_advisory_xact_lock(713501,94) then return null;end if;
 if exists(select 1 from jjack_private.art_backup_worker where expires_at>now()) then return null;end if;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 update jjack_private.art_backup_worker set token_hash=encode(sha256(convert_to(v_token,'UTF8')),'hex'),expires_at=now()+interval '3 minutes' where singleton;
 return net.http_post(url:='https://rblwvzokyblnmmdscvsd.supabase.co/functions/v1/jjack-art-backup-verify',headers:=jsonb_build_object('Content-Type','application/json','X-Jjack-Backup',v_token),body:=jsonb_build_object('path',p_path),timeout_milliseconds:=90000);
end $f$;
revoke all on function jjack_private.art_backup_verify_archive_enqueue(text) from public,anon,authenticated,service_role;
