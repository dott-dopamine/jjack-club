-- jjack_honor_admin_read (20261214234953)
-- Read-only owner dashboard. The Edge function validates the caller's JWT and passes the verified user ID.
CREATE OR REPLACE FUNCTION public.jjack_honor_admin(p_actor uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path TO '' AS $fn$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.dott_admin_members WHERE user_id=p_actor AND role='owner') THEN
  RAISE EXCEPTION 'Not authorized' USING errcode='42501';
 END IF;
 RETURN jsonb_build_object(
 'ok',true,
 'enabled',coalesce((SELECT enabled FROM jjack_private.honor_lifecycle_control WHERE singleton),false),
 'winners',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.period,x.category,x.nickname),'[]'::jsonb) FROM (
  SELECT 'monthly'::text period,w.category,w.score,a.nickname FROM jjack_private.honor_current_winners('monthly') w JOIN jjack_private.accounts a ON a.id=w.account_id
  UNION ALL SELECT 'all',w.category,w.score,a.nickname FROM jjack_private.honor_current_winners('all') w JOIN jjack_private.accounts a ON a.id=w.account_id
 ) x),
 'rules',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.period,x.category,x.name),'[]'::jsonb) FROM (
  SELECT r.period,r.category,r.item_id,c.name,r.enabled,
  coalesce(NOT c.approved AND c.price=0 AND c.rarity='특별' AND c.item_id<>'newbie_sparrow_badge' AND a.published_at IS NOT NULL AND jsonb_typeof(a.published)='object' AND a.published<>'{}'::jsonb,false) AS design_ready
  FROM jjack_private.honor_item_rules r JOIN jjack_private.catalog c USING(item_id) LEFT JOIN jjack_private.item_art a USING(item_id)
 ) x),
 'holders',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.granted_at DESC,x.nickname),'[]'::jsonb) FROM (
  SELECT a.nickname,c.name,h.granted_at,coalesce(ap.equipped @> jsonb_build_object(c.slot,c.item_id),false) AS equipped
  FROM jjack_private.honor_item_entitlements h JOIN jjack_private.accounts a ON a.id=h.account_id JOIN jjack_private.catalog c USING(item_id)
  LEFT JOIN jjack_private.appearance ap ON ap.account_id=h.account_id
 ) x),
 'preview',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.transition,x.nickname,x.name),'[]'::jsonb) FROM (
  SELECT a.nickname,c.name,p.transition FROM jjack_private.honor_entitlement_preview() p JOIN jjack_private.accounts a ON a.id=p.account_id JOIN jjack_private.catalog c USING(item_id)
 ) x),
 'history',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC,x.id DESC),'[]'::jsonb) FROM (
  SELECT e.id,e.created_at,coalesce(a.nickname,'탈퇴 회원') nickname,coalesce(c.name,e.item_id) name,e.action,e.unequipped,e.permanent_owned
  FROM jjack_private.honor_item_events e LEFT JOIN jjack_private.accounts a ON a.id=e.account_id LEFT JOIN jjack_private.catalog c USING(item_id)
  ORDER BY e.created_at DESC,e.id DESC LIMIT 100
 ) x),
 'archives',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.month_start DESC),'[]'::jsonb) FROM (
  SELECT r.month_start,r.closed_at,(SELECT coalesce(jsonb_agg(jsonb_build_object('category',k.key,'nickname',w->>'nickname','score',w->'score')),'[]'::jsonb) FROM jsonb_each(r.rankings) k CROSS JOIN LATERAL jsonb_array_elements(k.value) w WHERE w->>'rank'='1') AS winners
  FROM jjack_private.honor_monthly_records r ORDER BY r.month_start DESC LIMIT 12
 ) x)
 );
END $fn$;
REVOKE ALL ON FUNCTION public.jjack_honor_admin(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.jjack_honor_admin(uuid) TO service_role;
-- The invoker needs only SELECT on the control flag; no enable privilege.
GRANT SELECT ON jjack_private.honor_lifecycle_control TO service_role;

-- jjack_honor_admin_archive_read (20261214235010)
GRANT SELECT ON jjack_private.honor_monthly_records TO service_role;
