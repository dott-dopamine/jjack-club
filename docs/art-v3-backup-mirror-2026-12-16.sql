-- Separate private copy of verified image files, including compact-only sources.
-- No existing art rows are modified. Backup is in the same project, not off-site.
create table jjack_private.art_backup_verified(
 path text primary key check(path ~ '^[0-9a-f]{64}\.(png|webp)$'),
 bytes integer not null check(bytes between 1 and 210000),
 verified_at timestamptz not null default now()
);
alter table jjack_private.art_backup_verified enable row level security;
revoke all on jjack_private.art_backup_verified from public,anon,authenticated;
grant select,insert,update on jjack_private.art_backup_verified to service_role;
create table jjack_private.art_backup_worker(
 singleton boolean primary key default true check(singleton),
 token_hash text not null,
 expires_at timestamptz not null
);
alter table jjack_private.art_backup_worker enable row level security;
revoke all on jjack_private.art_backup_worker from public,anon,authenticated;
grant select on jjack_private.art_backup_worker to service_role;
insert into jjack_private.art_backup_worker values(true,'',now());

create function public.jjack_art_backup_batch(p_token text)
returns jsonb language plpgsql security invoker set search_path='' as $f$
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' or not exists(select 1 from jjack_private.art_backup_worker where expires_at>now() and token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex')) then raise exception 'not authorized' using errcode='42501';end if;
 return coalesce((select jsonb_agg(to_jsonb(x)) from (
 select v.path,v.bytes from jjack_private.art_storage_verified v
 left join jjack_private.art_backup_verified b on b.path=v.path and b.bytes=v.bytes
 left join storage.objects o on o.bucket_id='jjack-art-backup-private' and o.name=v.path and (o.metadata->>'size')::integer=v.bytes
 where b.path is null or o.id is null or b.verified_at < now()-interval '7 days'
 order by b.verified_at nulls first,v.path limit 12
 ) x),'[]'::jsonb);
end $f$;
create function public.jjack_art_backup_mark(p_token text,p_path text,p_bytes integer)
returns boolean language plpgsql security invoker set search_path='' as $f$
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' or not exists(select 1 from jjack_private.art_backup_worker where expires_at>now() and token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex')) then raise exception 'not authorized' using errcode='42501';end if;
 if not exists(select 1 from jjack_private.art_storage_verified v join storage.objects o on o.bucket_id='jjack-art-backup-private' and o.name=v.path where v.path=p_path and v.bytes=p_bytes and (o.metadata->>'size')::integer=p_bytes) then return false;end if;
 insert into jjack_private.art_backup_verified(path,bytes) values(p_path,p_bytes) on conflict(path) do update set bytes=excluded.bytes,verified_at=now();
 return true;
end $f$;
revoke all on function public.jjack_art_backup_batch(text),public.jjack_art_backup_mark(text,text,integer) from public,anon,authenticated,service_role;
grant execute on function public.jjack_art_backup_batch(text),public.jjack_art_backup_mark(text,text,integer) to service_role;
create function jjack_private.art_backup_enqueue()
returns bigint language plpgsql security invoker set search_path='' as $f$
declare v_token text;
begin
 if not pg_try_advisory_xact_lock(713501,94) then return null;end if;
 if not exists(select 1 from jjack_private.art_storage_verified v left join jjack_private.art_backup_verified b on b.path=v.path and b.bytes=v.bytes left join storage.objects o on o.bucket_id='jjack-art-backup-private' and o.name=v.path and (o.metadata->>'size')::integer=v.bytes where b.path is null or o.id is null or b.verified_at<now()-interval '7 days') then return null;end if;
 if exists(select 1 from jjack_private.art_backup_worker where expires_at>now()) then return null;end if;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 update jjack_private.art_backup_worker set token_hash=encode(sha256(convert_to(v_token,'UTF8')),'hex'),expires_at=now()+interval '2 minutes' where singleton;
 return net.http_post(url:='https://rblwvzokyblnmmdscvsd.supabase.co/functions/v1/jjack-art-backup-sync',headers:=jsonb_build_object('Content-Type','application/json','X-Jjack-Backup',v_token),body:='{}'::jsonb,timeout_milliseconds:=55000);
end $f$;
revoke all on function jjack_private.art_backup_enqueue() from public,anon,authenticated,service_role;
