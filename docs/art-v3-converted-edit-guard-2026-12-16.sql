-- Preserve editing access for already-converted, trusted compact artwork.
-- Legacy items are NOT enrolled or converted by this change.
create or replace function jjack_private.art_v3_new_eligible(p_item text)
returns boolean language sql stable security invoker set search_path='' as $f$
 select exists(
  select 1 from jjack_private.catalog c
  left join jjack_private.item_art a on a.item_id=c.item_id
  where c.item_id=p_item and c.slot in ('hat','acc','clothes','bg','color','eyes')
  and (
   (exists(select 1 from jjack_private.art_v3_new_items n where n.item_id=c.item_id)
    and c.rarity in ('일반','희귀','영웅','전설') and not c.approved
    and coalesce(a.revision,0)=0 and a.draft is null and a.published is null
    and not exists(select 1 from jjack_private.item_art_history h where h.item_id=c.item_id))
   or
   ((a.draft->'version'='3'::jsonb or a.published->'version'='3'::jsonb)
    and (a.draft is null or (a.draft->'version'='3'::jsonb and jjack_private.art_v3_stored_valid(a.draft)))
    and (a.published is null or (a.published->'version'='3'::jsonb and jjack_private.art_v3_stored_valid(a.published))))
  )
 )
$f$;
