-- Additive, private image mirror. No existing catalogue, art or history rows are modified.
create extension if not exists pg_net with schema extensions;
create table if not exists jjack_private.art_storage_verified (
  path text primary key check(path ~ '^[0-9a-f]{64}\.(png|webp)$'),
  bytes integer not null check(bytes>0 and bytes<=210000),
  verified_at timestamptz not null default now()
);
alter table jjack_private.art_storage_verified enable row level security;
revoke all on jjack_private.art_storage_verified from public,anon,authenticated;
grant select,insert,update on jjack_private.art_storage_verified to service_role;
create table if not exists jjack_private.art_storage_worker (
  singleton boolean primary key default true check(singleton),
  secret_id uuid not null,
  token_hash text not null
);
alter table jjack_private.art_storage_worker enable row level security;
revoke all on jjack_private.art_storage_worker from public,anon,authenticated;
grant select on jjack_private.art_storage_worker to service_role;
do $body$
declare v_token text; v_id uuid;
begin
 if not exists(select 1 from jjack_private.art_storage_worker) then
  v_token:=encode(extensions.gen_random_bytes(32),'hex');
  v_id:=vault.create_secret(v_token,'jjack_art_storage_worker_v1','Private art mirror worker authentication');
  insert into jjack_private.art_storage_worker(singleton,secret_id,token_hash) values(true,v_id,encode(sha256(convert_to(v_token,'UTF8')),'hex'));
 end if;
end $body$;
create or replace view jjack_private.art_storage_sources with (security_invoker=true) as
with art as (
 select draft,published from jjack_private.item_art
 union all select draft,published from jjack_private.item_art_history
), images as (
 select distinct x->>'image' as image from art cross join lateral (values(draft->'front'),(draft->'back'),(published->'front'),(published->'back')) t(x)
 where x->>'image' ~ '^data:image/(png|webp);base64,[A-Za-z0-9+/]+={0,2}$'
), decoded as (
 select image,decode(split_part(image,',',2),'base64') as bin,case when image like 'data:image/png;%' then 'png' else 'webp' end as ext from images
)
select distinct on (path) path,image,bytes from
(select encode(sha256(bin),'hex')||'.'||ext as path,image,octet_length(bin) as bytes from decoded) d order by path;
revoke all on jjack_private.art_storage_sources from public,anon,authenticated;
grant select on jjack_private.art_storage_sources to service_role;
create or replace function public.jjack_art_storage_batch(p_token text)
returns jsonb language plpgsql set search_path='' as $body$
begin
 if p_token is null or length(p_token)<>64 or not exists(select 1 from jjack_private.art_storage_worker where token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex')) then
  raise exception 'not authorized' using errcode='42501';
 end if;
 return coalesce((select jsonb_agg(to_jsonb(x)) from (
  select s.path,s.image,s.bytes from jjack_private.art_storage_sources s
  left join jjack_private.art_storage_verified v using(path)
  where v.path is null order by s.path limit 12
 ) x),'[]'::jsonb);
end $body$;
create or replace function public.jjack_art_storage_mark(p_token text,p_path text,p_bytes integer)
returns boolean language plpgsql set search_path='' as $body$
begin
 if p_token is null or length(p_token)<>64 or not exists(select 1 from jjack_private.art_storage_worker where token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex')) then
  raise exception 'not authorized' using errcode='42501';
 end if;
 if not exists(select 1 from storage.objects where bucket_id='jjack-art-private' and name=p_path and (metadata->>'size')::integer=p_bytes) then return false; end if;
 insert into jjack_private.art_storage_verified(path,bytes) values(p_path,p_bytes) on conflict(path) do update set bytes=excluded.bytes,verified_at=now();
 return true;
end $body$;
revoke all on function public.jjack_art_storage_batch(text),public.jjack_art_storage_mark(text,text,integer) from public,anon,authenticated;
grant execute on function public.jjack_art_storage_batch(text),public.jjack_art_storage_mark(text,text,integer) to service_role;
create or replace function jjack_private.art_storage_enqueue()
returns bigint language plpgsql set search_path='' as $body$
declare v_token text;
begin
 if not exists(select 1 from jjack_private.art_storage_sources s left join jjack_private.art_storage_verified v using(path) where v.path is null) then return null; end if;
 select d.decrypted_secret into strict v_token from vault.decrypted_secrets d join jjack_private.art_storage_worker w on w.secret_id=d.id;
 return net.http_post(url:='https://rblwvzokyblnmmdscvsd.supabase.co/functions/v1/jjack-art-storage-sync',headers:=jsonb_build_object('Content-Type','application/json','X-Jjack-Worker',v_token),body:='{}'::jsonb,timeout_milliseconds:=55000);
end $body$;
revoke all on function jjack_private.art_storage_enqueue() from public,anon,authenticated,service_role;
