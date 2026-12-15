-- Owner-approved single-item pilot. History is intentionally NOT compacted.
do $pilot$
declare a jjack_private.item_art%rowtype; c jjack_private.catalog%rowtype; ref jsonb; images jsonb:='{}'; k text; layer jsonb; owner_id uuid;
begin
 select * into strict c from jjack_private.catalog where item_id='sparkle_eyes' for update;
 select * into strict a from jjack_private.item_art where item_id=c.item_id for update;
 if c.rarity<>'일반' or not c.approved or a.revision<>2 or a.draft is not null or md5(a.published::text) is distinct from 'a86dfd6f1222cc59ddf0ac650f506847'
 or exists(select 1 from jjack_private.inventory where item_id=c.item_id)
 or exists(select 1 from jjack_private.honor_item_rules where item_id=c.item_id) then raise exception 'pilot scope changed';end if;
 if not exists(select 1 from jjack_private.item_art_history h where h.item_id=c.item_id and h.revision=a.revision and h.published::text=a.published::text) then raise exception 'rollback original missing';end if;
 if not exists(select 1 from net._http_response where id=51 and status_code=200 and (content::jsonb->>'matches_current_manifest')='true' and content::jsonb->>'sha256'='6da1ea0aef0a9a78d836eb146b83d5e52a5fa15f2e1b70f81ae7ba24907c81b7' and created>now()-interval '15 minutes') then raise exception 'fresh archive verification required';end if;
 ref:=jjack_private.art_reference_v3_pack(a.published);
 if not jjack_private.art_v3_stored_valid(ref) or not jjack_private.art_v3_backup_ready(ref) then raise exception 'backup not ready';end if;
 foreach k in array array['front','back'] loop
  layer:=a.published->k;
  if layer is not null and layer<>'null'::jsonb then images:=images||jsonb_build_object(substr(ref#>>array['art',k,'image'],9),layer->>'image');end if;
 end loop;
 if jjack_private.art_reference_v3_unpack(ref,images)::text is distinct from a.published::text then raise exception 'restore mismatch';end if;
 update jjack_private.item_art set published=ref where item_id=c.item_id;
 if not exists(select 1 from jjack_private.item_art x where x.item_id=c.item_id and x.revision=a.revision and x.updated_at=a.updated_at and x.published_at is not distinct from a.published_at and x.published->>'legacy_hash'=md5(a.published::text)) then raise exception 'metadata mismatch';end if;
 select user_id into strict owner_id from public.dott_admin_members where role='owner';
 if not public.jjack_art_v3_controlled_ready(owner_id,c.item_id,a.revision) then raise exception 'edit blocked';end if;
end $pilot$;
