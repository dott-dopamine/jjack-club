CREATE OR REPLACE FUNCTION public.jjack_art_v3_qa(p_token text, p_action text, p_art jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare src record; ref jsonb; a jjack_private.art_v3_qa_fixture%rowtype;
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' or not exists(select 1 from jjack_private.art_backup_worker where expires_at>now() and token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex')) then raise exception 'not authorized' using errcode='42501';end if;
 select v.path,v.bytes into src from jjack_private.art_storage_verified v
 join jjack_private.art_backup_verified b on b.path=v.path and b.bytes=v.bytes
 left join jjack_private.art_storage_sources s on s.path=v.path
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
end $function$
;