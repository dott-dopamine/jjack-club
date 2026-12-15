-- Art-only export manifest, built from a single DB snapshot. No member or economy data.
create function jjack_private.art_backup_ref(p jsonb)
returns jsonb language sql stable strict security invoker set search_path='' as $f$
 select case when p->'version'='3'::jsonb then p else jjack_private.art_reference_v3_pack(p) end
$f$;
revoke all on function jjack_private.art_backup_ref(jsonb) from public,anon,authenticated;
grant execute on function jjack_private.art_backup_ref(jsonb) to service_role;
create function public.jjack_art_backup_manifest(p_token text)
returns jsonb language plpgsql stable security invoker set search_path='' as $f$
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' or not exists(select 1 from jjack_private.art_backup_worker where expires_at>now() and token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex')) then raise exception 'not authorized' using errcode='42501';end if;
 if exists(select 1 from jjack_private.art_storage_verified v left join jjack_private.art_backup_verified b on b.path=v.path and b.bytes=v.bytes left join storage.objects o on o.bucket_id='jjack-art-backup-private' and o.name=v.path and (o.metadata->>'size')::integer=v.bytes where b.path is null or o.id is null) then raise exception 'backup incomplete';end if;
 return jsonb_build_object(
 'format','jjack-art-backup-v3','created_at',now(),
 'current',coalesce((select jsonb_agg((to_jsonb(a)-'draft'-'published')||jsonb_build_object('draft',jjack_private.art_backup_ref(a.draft),'published',jjack_private.art_backup_ref(a.published)) order by a.item_id) from jjack_private.item_art a),'[]'::jsonb),
 'history',coalesce((select jsonb_agg((to_jsonb(a)-'draft'-'published')||jsonb_build_object('draft',jjack_private.art_backup_ref(a.draft),'published',jjack_private.art_backup_ref(a.published)) order by a.item_id,a.revision) from jjack_private.item_art_history a),'[]'::jsonb),
 'files',coalesce((select jsonb_agg(jsonb_build_object('path',v.path,'bytes',v.bytes,'storage_only',s.path is null) order by v.path) from jjack_private.art_storage_verified v left join jjack_private.art_storage_sources s using(path)),'[]'::jsonb)
 );
end $f$;
revoke all on function public.jjack_art_backup_manifest(text) from public,anon,authenticated,service_role;
grant execute on function public.jjack_art_backup_manifest(text) to service_role;
create function jjack_private.art_backup_export_enqueue()
returns bigint language plpgsql security invoker set search_path='' as $f$
declare v_token text;
begin
 if not pg_try_advisory_xact_lock(713501,94) then return null;end if;
 if exists(select 1 from jjack_private.art_backup_worker where expires_at>now()) then return null;end if;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 update jjack_private.art_backup_worker set token_hash=encode(sha256(convert_to(v_token,'UTF8')),'hex'),expires_at=now()+interval '3 minutes' where singleton;
 return net.http_post(url:='https://rblwvzokyblnmmdscvsd.supabase.co/functions/v1/jjack-art-backup-export',headers:=jsonb_build_object('Content-Type','application/json','X-Jjack-Backup',v_token),body:='{}'::jsonb,timeout_milliseconds:=90000);
end $f$;
revoke all on function jjack_private.art_backup_export_enqueue() from public,anon,authenticated,service_role;
