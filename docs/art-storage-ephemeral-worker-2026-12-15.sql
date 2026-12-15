-- Supabase owns pg_net ACLs; avoid a durable credential in its transient queue.
alter table jjack_private.art_storage_worker add column if not exists expires_at timestamptz not null default '-infinity';
update jjack_private.art_storage_worker set token_hash=encode(sha256(extensions.gen_random_bytes(32)),'hex'),expires_at='-infinity';
create or replace function public.jjack_art_storage_batch(p_token text)
returns jsonb language plpgsql set search_path='' as $body$
begin
 if p_token is null or length(p_token)<>64 or not exists(select 1 from jjack_private.art_storage_worker where expires_at>now() and token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex')) then
  raise exception 'not authorized' using errcode='42501';
 end if;
 return coalesce((select jsonb_agg(to_jsonb(x)) from (
  select s.path,s.image,s.bytes from jjack_private.art_storage_sources s
  left join jjack_private.art_storage_verified v using(path)
  left join storage.objects o on o.bucket_id='jjack-art-private' and o.name=s.path
  where v.path is null or o.id is null order by s.path limit 12
 ) x),'[]'::jsonb);
end $body$;
create or replace function public.jjack_art_storage_mark(p_token text,p_path text,p_bytes integer)
returns boolean language plpgsql set search_path='' as $body$
begin
 if p_token is null or length(p_token)<>64 or not exists(select 1 from jjack_private.art_storage_worker where expires_at>now() and token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex')) then
  raise exception 'not authorized' using errcode='42501';
 end if;
 if not exists(select 1 from storage.objects where bucket_id='jjack-art-private' and name=p_path and (metadata->>'size')::integer=p_bytes) then return false; end if;
 insert into jjack_private.art_storage_verified(path,bytes) values(p_path,p_bytes) on conflict(path) do update set bytes=excluded.bytes,verified_at=now();
 return true;
end $body$;
create or replace function jjack_private.art_storage_enqueue()
returns bigint language plpgsql set search_path='' as $body$
declare v_token text;
begin
 if not pg_try_advisory_xact_lock(713501,93) then return null;end if;
 if not exists(select 1 from jjack_private.art_storage_sources s left join jjack_private.art_storage_verified v using(path) left join storage.objects o on o.bucket_id='jjack-art-private' and o.name=s.path where v.path is null or o.id is null) then return null; end if;
 if exists(select 1 from jjack_private.art_storage_worker where expires_at>now()) then return null; end if;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 update jjack_private.art_storage_worker set token_hash=encode(sha256(convert_to(v_token,'UTF8')),'hex'),expires_at=now()+interval '2 minutes' where singleton;
 return net.http_post(url:='https://rblwvzokyblnmmdscvsd.supabase.co/functions/v1/jjack-art-storage-sync',headers:=jsonb_build_object('Content-Type','application/json','X-Jjack-Worker',v_token),body:='{}'::jsonb,timeout_milliseconds:=55000);
end $body$;
revoke all on function public.jjack_art_storage_batch(text),public.jjack_art_storage_mark(text,text,integer) from public,anon,authenticated;
grant execute on function public.jjack_art_storage_batch(text),public.jjack_art_storage_mark(text,text,integer) to service_role;
revoke all on function jjack_private.art_storage_enqueue() from public,anon,authenticated,service_role;
