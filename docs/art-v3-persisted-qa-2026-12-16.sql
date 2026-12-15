-- Isolated persistent QA fixture. Not joined to catalog, inventory, or live item_art.
create table jjack_private.art_v3_qa_fixture(
 singleton boolean primary key default true check(singleton),
 revision bigint not null,
 draft jsonb,
 published jsonb,
 history jsonb not null,
 original_bytes integer not null,
 updated_at timestamptz not null default now(),
 check(draft is null or (draft->'version'='3'::jsonb and draft::text not like '%data:image/%')),
 check(published is null or (published->'version'='3'::jsonb and published::text not like '%data:image/%')),
 check(history::text not like '%data:image/%')
);
alter table jjack_private.art_v3_qa_fixture enable row level security;
revoke all on jjack_private.art_v3_qa_fixture from public,anon,authenticated;
grant select,insert,update on jjack_private.art_v3_qa_fixture to service_role;
create function public.jjack_art_v3_qa(p_token text,p_action text,p_art jsonb default null)
returns jsonb language plpgsql security invoker set search_path='' as $f$
declare src record; ref jsonb; a jjack_private.art_v3_qa_fixture%rowtype;
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' or not exists(select 1 from jjack_private.art_backup_worker where expires_at>now() and token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex')) then raise exception 'not authorized' using errcode='42501';end if;
 select v.path,v.bytes into src from jjack_private.art_storage_verified v
 join jjack_private.art_backup_verified b on b.path=v.path and b.bytes=v.bytes
 left join jjack_private.art_storage_sources s using(path)
 where s.path is null order by v.path limit 1;
 if not found then raise exception 'no storage-only fixture';end if;
 if p_action='source' then return jsonb_build_object('path',src.path,'bytes',src.bytes);end if;
 if p_action='save' then
  if not jjack_private.valid_art(p_art) then raise exception 'invalid art';end if;
  ref:=jjack_private.art_reference_v3_pack(p_art);
  if ref->'files' is distinct from jsonb_build_object(src.path,src.bytes) or not jjack_private.art_v3_backup_ready(ref) then raise exception 'fixture mismatch';end if;
  insert into jjack_private.art_v3_qa_fixture(singleton,revision,draft,published,history,original_bytes)
  values(true,1,ref,null,jsonb_build_array(jsonb_build_object('revision',1,'draft',ref,'published',null)),octet_length(p_art::text))
  on conflict(singleton) do nothing;
  if not found then raise exception 'fixture already exists';end if;
  return jsonb_build_object('ok',true,'revision',1);
 end if;
 select * into strict a from jjack_private.art_v3_qa_fixture where singleton for update;
 if p_action='publish' then
  if a.revision<>1 or not jjack_private.art_v3_stored_valid(a.draft) or not jjack_private.art_v3_backup_ready(a.draft) then raise exception 'fixture invalid';end if;
  update jjack_private.art_v3_qa_fixture set revision=2,published=draft,draft=null,history=history||jsonb_build_array(jsonb_build_object('revision',2,'draft',null,'published',draft)),updated_at=now() where singleton;
  return jsonb_build_object('ok',true,'revision',2);
 end if;
 if p_action='get' then return to_jsonb(a);end if;
 raise exception 'invalid action';
end $f$;
revoke all on function public.jjack_art_v3_qa(text,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.jjack_art_v3_qa(text,text,jsonb) to service_role;
create function jjack_private.art_v3_qa_enqueue(p_phase text)
returns bigint language plpgsql security invoker set search_path='' as $f$
declare v_token text;
begin
 if p_phase not in ('write','read') then raise exception 'invalid phase';end if;
 if not pg_try_advisory_xact_lock(713501,94) then return null;end if;
 if exists(select 1 from jjack_private.art_backup_worker where expires_at>now()) then return null;end if;
 v_token:=encode(extensions.gen_random_bytes(32),'hex');
 update jjack_private.art_backup_worker set token_hash=encode(sha256(convert_to(v_token,'UTF8')),'hex'),expires_at=now()+interval '2 minutes' where singleton;
 return net.http_post(url:='https://rblwvzokyblnmmdscvsd.supabase.co/functions/v1/jjack-art-v3-qa',headers:=jsonb_build_object('Content-Type','application/json','X-Jjack-Backup',v_token),body:=jsonb_build_object('phase',p_phase),timeout_milliseconds:=55000);
end $f$;
revoke all on function jjack_private.art_v3_qa_enqueue(text) from public,anon,authenticated,service_role;
