-- Batch the existing exact V3 codec; no table data or permissions on art are modified.
-- Each input was already authorized by jjack_art_member_batch_exact in the Edge Function.
create function public.jjack_art_reference_v3_unpack_batch(p_entries jsonb)
returns jsonb
language plpgsql
immutable
strict
security invoker
set search_path = ''
as $function$
declare entry jsonb; restored text; result jsonb := '[]'::jsonb;
begin
  if jsonb_typeof(p_entries) is distinct from 'array' then
    raise exception 'invalid art batch';
  end if;
  if jsonb_array_length(p_entries) not between 1 and 8
     or octet_length(p_entries::text)>6200000 then
    raise exception 'invalid art batch size';
  end if;
  for entry in select value from jsonb_array_elements(p_entries) loop
    restored := null;
    begin
      if jsonb_typeof(entry) is distinct from 'object'
         or jsonb_typeof(entry->'ref_text') is distinct from 'string'
         or jsonb_typeof(entry->'images') is distinct from 'object' then
        raise exception 'invalid art batch entry';
      end if;
      -- Reuse exact legacy hash/size/coordinate validation and original image hash verification.
      restored := public.jjack_art_reference_v3_unpack_text(entry->>'ref_text',entry->'images');
    exception when others then
      restored := null;
    end;
    result := result || jsonb_build_array(restored);
  end loop;
  return result;
end
$function$;
revoke all on function public.jjack_art_reference_v3_unpack_batch(jsonb) from public, anon, authenticated;
grant execute on function public.jjack_art_reference_v3_unpack_batch(jsonb) to service_role;
notify pgrst, 'reload schema';
