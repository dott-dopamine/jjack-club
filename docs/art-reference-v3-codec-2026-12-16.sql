-- V3 compatibility codec. Additive only; no production art rows or live callers changed.
-- Pack only verified, immutable Storage images. Keep original JSON hash and validation result.
-- Unpack accepts exact data URIs constructed from downloaded files by a trusted server.
-- The envelope is internal, never accepted directly from a browser as proof of approval.
create function jjack_private.art_reference_v3_pack(p_art jsonb)
returns jsonb language plpgsql stable strict security invoker set search_path='' as $fn$
declare a jsonb:=p_art; files jsonb:='{}'; k text; layer jsonb; img text;
  m text[]; b bytea; v_path text; n integer;
begin
 if jsonb_typeof(p_art)<>'object' or octet_length(p_art::text)>600000 then raise exception 'invalid art document'; end if;
 foreach k in array array['front','back'] loop
  layer:=p_art->k;
  if layer is null or layer='null'::jsonb then continue; end if;
  if jsonb_typeof(layer)<>'object' or jsonb_typeof(layer->'image') is distinct from 'string' then raise exception 'invalid art layer'; end if;
  img:=layer->>'image';
  m:=regexp_match(img,'^data:image/(png|webp);base64,([A-Za-z0-9+/]+={0,2})$');
  if m is null or length(img)>280000 then raise exception 'invalid image'; end if;
  b:=decode(m[2],'base64'); n:=octet_length(b);
  if n not between 1 and 210000 or replace(encode(b,'base64'),chr(10),'')<>m[2] then raise exception 'noncanonical image'; end if;
  v_path:=encode(sha256(b),'hex')||'.'||m[1];
  if not exists(select 1 from jjack_private.art_storage_verified v join storage.objects o
    on o.bucket_id='jjack-art-private' and o.name=v.path
    where v.path=v_path and v.bytes=n and (o.metadata->>'size')::integer=n) then
   raise exception 'image not verified';
  end if;
  files:=files||jsonb_build_object(v_path,n);
  a:=jsonb_set(a,array[k,'image'],to_jsonb('storage:'||v_path),false);
 end loop;
 return jsonb_build_object('version',3,'art',a,'files',files,'legacy_hash',md5(p_art::text),'legacy_valid',jjack_private.valid_art(p_art));
end $fn$;

create function jjack_private.art_reference_v3_unpack(p_ref jsonb,p_images jsonb)
returns jsonb language plpgsql immutable strict security invoker set search_path='' as $fn$
declare a jsonb:=p_ref->'art'; files jsonb:=p_ref->'files'; used jsonb:='{}'; k text; layer jsonb;
  v_path text; img text; m text[]; b bytea; n integer;
begin
 if jsonb_typeof(p_ref) is distinct from 'object' or p_ref->'version' is distinct from '3'::jsonb
 or jsonb_typeof(a) is distinct from 'object' or jsonb_typeof(files) is distinct from 'object'
 or jsonb_typeof(p_images) is distinct from 'object'
 or jsonb_typeof(p_ref->'legacy_hash') is distinct from 'string'
 or coalesce(p_ref->>'legacy_hash','') !~ '^[0-9a-f]{32}$'
 or jsonb_typeof(p_ref->'legacy_valid') is distinct from 'boolean' then raise exception 'invalid reference envelope'; end if;
 foreach k in array array['front','back'] loop
  layer:=a->k;
  if layer is null or layer='null'::jsonb then continue; end if;
  if jsonb_typeof(layer)<>'object' or jsonb_typeof(layer->'image') is distinct from 'string'
   or coalesce(layer->>'image','') !~ '^storage:[0-9a-f]{64}\.(png|webp)$' then raise exception 'invalid reference layer'; end if;
  v_path:=substr(layer->>'image',9);
  if jsonb_typeof(files->v_path) is distinct from 'number' or jsonb_typeof(p_images->v_path) is distinct from 'string' then raise exception 'missing image'; end if;
  img:=p_images->>v_path;
  m:=regexp_match(img,'^data:image/(png|webp);base64,([A-Za-z0-9+/]+={0,2})$');
  if m is null or length(img)>280000 then raise exception 'invalid image'; end if;
  b:=decode(m[2],'base64'); n:=octet_length(b);
  if n not between 1 and 210000 or files->v_path is distinct from to_jsonb(n)
   or v_path<>encode(sha256(b),'hex')||'.'||m[1]
   or replace(encode(b,'base64'),chr(10),'')<>m[2] then raise exception 'image integrity mismatch'; end if;
  used:=used||jsonb_build_object(v_path,n);
  a:=jsonb_set(a,array[k,'image'],to_jsonb(img),false);
 end loop;
 if used is distinct from files or md5(a::text) is distinct from p_ref->>'legacy_hash'
 or to_jsonb(jjack_private.valid_art(a)) is distinct from p_ref->'legacy_valid' then raise exception 'art integrity mismatch'; end if;
 return a;
end $fn$;
revoke all on function jjack_private.art_reference_v3_pack(jsonb),jjack_private.art_reference_v3_unpack(jsonb,jsonb) from public,anon,authenticated,service_role;
-- No grants to API roles; future trusted integration requires separate reviewed permission changes.
