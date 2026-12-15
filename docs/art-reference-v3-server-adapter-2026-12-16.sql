-- Server-only entrypoints for the private V3 codec. No live data or existing functions changed.
create function public.jjack_art_reference_v3_pack(p_art jsonb)
returns jsonb language sql stable strict security invoker set search_path='' as $$
 select jjack_private.art_reference_v3_pack(p_art)
$$;
create function public.jjack_art_reference_v3_unpack(p_ref jsonb,p_images jsonb)
returns jsonb language sql immutable strict security invoker set search_path='' as $$
 select jjack_private.art_reference_v3_unpack(p_ref,p_images)
$$;
revoke all on function public.jjack_art_reference_v3_pack(jsonb),public.jjack_art_reference_v3_unpack(jsonb,jsonb) from public,anon,authenticated,service_role;
grant execute on function jjack_private.art_reference_v3_pack(jsonb),jjack_private.art_reference_v3_unpack(jsonb,jsonb),public.jjack_art_reference_v3_pack(jsonb),public.jjack_art_reference_v3_unpack(jsonb,jsonb) to service_role;
