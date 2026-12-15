-- Exact art transport: only the existing authorized read result is wrapped.
-- JSON strings preserve PostgreSQL numeric text while crossing the JS runtime.
create function jjack_private.art_exact_fields(p_result jsonb,p_keys text[])
returns jsonb language plpgsql immutable strict security invoker set search_path='' as $f$
declare k text; d jsonb:=p_result;
begin
 if d->>'ok' is distinct from 'true' then return d;end if;
 foreach k in array p_keys loop
  if d->k is not null and d->k<>'null'::jsonb then d:=jsonb_set(d,array[k],to_jsonb((d->k)::text),false);end if;
 end loop;
 return d;
end $f$;
create function jjack_private.art_exact_map(p_result jsonb)
returns jsonb language sql immutable strict security invoker set search_path='' as $f$
 select case when p_result->>'ok'='true' and jsonb_typeof(p_result->'art')='object'
 then jsonb_set(p_result,'{art}',coalesce((select jsonb_object_agg(k,case when v='null'::jsonb then v else to_jsonb(v::text) end) from jsonb_each(p_result->'art') e(k,v)),'{}'::jsonb),false)
 else p_result end
$f$;
create function public.jjack_art_member_exact(p_token text,p_item text)
returns jsonb language sql security invoker set search_path='' as $f$
 select jjack_private.art_exact_fields(public.jjack_art_member(p_token,p_item),array['art'])
$f$;
create function public.jjack_art_admin_read_exact(p_actor uuid,p_action text,p_item text,p_payload jsonb,p_revision bigint)
returns jsonb language plpgsql security invoker set search_path='' as $f$
begin
 if p_action not in ('get','history_get') or p_action is null then raise exception 'read only';end if;
 return jjack_private.art_exact_fields(public.jjack_art_admin(p_actor,p_action,p_item,p_payload,p_revision),array['draft','published']);
end $f$;
create function public.jjack_art_member_batch_exact(p_token text,p_items text[])
returns jsonb language sql security invoker set search_path='' as $f$
 select jjack_private.art_exact_map(public.jjack_art_member_batch(p_token,p_items))
$f$;
create function public.jjack_honor_portal_exact(p_token text,p_period text)
returns jsonb language sql security invoker set search_path='' as $f$
 select jjack_private.art_exact_map(public.jjack_honor_portal(p_token,p_period))
$f$;
create function public.jjack_art_reference_v3_pack_text(p_art_text text)
returns text language plpgsql stable strict security invoker set search_path='' as $f$
begin
 if octet_length(p_art_text)>620000 then raise exception 'art too large';end if;
 return jjack_private.art_reference_v3_pack(p_art_text::jsonb)::text;
end $f$;
create function public.jjack_art_reference_v3_unpack_text(p_ref_text text,p_images jsonb)
returns text language plpgsql immutable strict security invoker set search_path='' as $f$
begin
 if octet_length(p_ref_text)>120000 or octet_length(p_images::text)>620000 then raise exception 'invalid art size';end if;
 return jjack_private.art_reference_v3_unpack(p_ref_text::jsonb,p_images)::text;
end $f$;
revoke all on function jjack_private.art_exact_fields(jsonb,text[]),jjack_private.art_exact_map(jsonb),public.jjack_art_member_exact(text,text),public.jjack_art_admin_read_exact(uuid,text,text,jsonb,bigint),public.jjack_art_member_batch_exact(text,text[]),public.jjack_honor_portal_exact(text,text),public.jjack_art_reference_v3_pack_text(text),public.jjack_art_reference_v3_unpack_text(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function jjack_private.art_exact_fields(jsonb,text[]),jjack_private.art_exact_map(jsonb),public.jjack_art_member_exact(text,text),public.jjack_art_admin_read_exact(uuid,text,text,jsonb,bigint),public.jjack_art_member_batch_exact(text,text[]),public.jjack_honor_portal_exact(text,text),public.jjack_art_reference_v3_pack_text(text),public.jjack_art_reference_v3_unpack_text(text,jsonb) to service_role;
