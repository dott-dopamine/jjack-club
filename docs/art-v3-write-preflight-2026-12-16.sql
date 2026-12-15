-- Write-only route preflight: validate owner, revision, and payload BEFORE upload.
create function public.jjack_art_v3_preflight(p_actor uuid,p_item text,p_payload jsonb,p_revision bigint)
returns jsonb language plpgsql stable security invoker set search_path='' as $f$
declare c jjack_private.catalog%rowtype; a jjack_private.item_art%rowtype;
begin
 if not exists(select 1 from public.dott_admin_members where user_id=p_actor and role='owner') then raise exception 'Not authorized' using errcode='42501';end if;
 select * into c from jjack_private.catalog where item_id=p_item;
 if not found or c.slot not in ('hat','acc','clothes','bg','color','eyes') then return jsonb_build_object('ok',false,'code','unsupported');end if;
 select * into a from jjack_private.item_art where item_id=p_item;
 if p_revision is distinct from coalesce(a.revision,0) then return jsonb_build_object('ok',false,'code','conflict');end if;
 if (a.draft is not null and a.draft->'version' is distinct from '3'::jsonb) or (a.published is not null and a.published->'version' is distinct from '3'::jsonb) then return jsonb_build_object('ok',false,'code','legacy_item');end if;
 if p_payload->'version'='3'::jsonb or not jjack_private.valid_art(p_payload) or (c.slot='bg' and (coalesce(p_payload->'front'->'enabled','true'::jsonb)<>'true'::jsonb or (p_payload->'back' is not null and p_payload->'back'<>'null'::jsonb) or p_payload->'front'->'pos' is distinct from '[-5,-38,166,194]'::jsonb)) then return jsonb_build_object('ok',false,'code','invalid_art');end if;
 return jsonb_build_object('ok',true);
end $f$;
revoke all on function public.jjack_art_v3_preflight(uuid,text,jsonb,bigint) from public,anon,authenticated,service_role;
grant execute on function public.jjack_art_v3_preflight(uuid,text,jsonb,bigint) to service_role;
