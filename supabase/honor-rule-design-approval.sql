-- jjack_honor_rule_design_approval (20261215001243)
-- Honor rule approval is separate from shop sale approval and bound to published artwork.
ALTER TABLE jjack_private.honor_item_rules ADD COLUMN IF NOT EXISTS approved_art_hash text, ADD COLUMN IF NOT EXISTS approved_at timestamptz;
CREATE OR REPLACE FUNCTION jjack_private.honor_art_hash(p_item text)
RETURNS text LANGUAGE sql STABLE SET search_path TO '' AS $fn$
SELECT md5(a.published::text) FROM jjack_private.catalog c JOIN jjack_private.item_art a USING(item_id)
WHERE c.item_id=p_item AND NOT c.approved AND c.price=0 AND c.rarity='특별' AND c.item_id<>'newbie_sparrow_badge'
AND a.published_at IS NOT NULL AND jjack_private.valid_art(a.published)
$fn$;
REVOKE ALL ON FUNCTION jjack_private.honor_art_hash(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION jjack_private.honor_art_hash(text) TO service_role;
CREATE OR REPLACE FUNCTION public.jjack_honor_rule_save(p_actor uuid,p_period text,p_category text,p_item text,p_enabled boolean,p_expected jsonb,p_art_hash text)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' AS $fn$
DECLARE old_rule jjack_private.honor_item_rules%rowtype; current_state jsonb; artwork text;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.dott_admin_members WHERE user_id=p_actor AND role='owner') THEN RAISE EXCEPTION 'Not authorized' USING errcode='42501'; END IF;
 IF p_period IS NULL OR p_period NOT IN ('monthly','all') OR p_category IS NULL OR p_category NOT IN ('overall','wins','score','play','missions','collection') OR p_item IS NULL OR p_enabled IS NULL OR p_item !~ '^[A-Za-z0-9_-]{1,64}$' THEN RETURN jsonb_build_object('ok',false,'code','invalid'); END IF;
 IF NOT pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended('jjack-honor-scheduled',0)) OR NOT pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended('jjack-honor-reconcile',0)) THEN RETURN jsonb_build_object('ok',false,'code','busy'); END IF;
 IF coalesce((SELECT enabled FROM jjack_private.honor_lifecycle_control WHERE singleton),true) THEN RETURN jsonb_build_object('ok',false,'code','live_locked'); END IF;
 IF NOT EXISTS(SELECT 1 FROM jjack_private.catalog WHERE item_id=p_item AND rarity='특별' AND price=0 AND NOT approved AND item_id<>'newbie_sparrow_badge') THEN RETURN jsonb_build_object('ok',false,'code','invalid_item'); END IF;
 SELECT * INTO old_rule FROM jjack_private.honor_item_rules WHERE period=p_period AND category=p_category AND item_id=p_item FOR UPDATE;
 IF FOUND THEN current_state:=jsonb_build_object('enabled',old_rule.enabled,'approved_art_hash',old_rule.approved_art_hash); ELSE current_state:='null'::jsonb; END IF;
 IF current_state IS DISTINCT FROM coalesce(p_expected,'null'::jsonb) THEN RETURN jsonb_build_object('ok',false,'code','conflict'); END IF;
 IF p_enabled THEN
  artwork:=jjack_private.honor_art_hash(p_item);
  IF artwork IS NULL OR artwork IS DISTINCT FROM p_art_hash OR EXISTS(SELECT 1 FROM jjack_private.item_art WHERE item_id=p_item AND draft IS NOT NULL) THEN RETURN jsonb_build_object('ok',false,'code','design_required'); END IF;
 END IF;
 IF current_state=jsonb_build_object('enabled',p_enabled,'approved_art_hash',artwork) THEN RETURN jsonb_build_object('ok',true,'unchanged',true); END IF;
 INSERT INTO jjack_private.honor_item_rules(period,category,item_id,enabled,approved_art_hash,approved_at) VALUES(p_period,p_category,p_item,p_enabled,artwork,CASE WHEN p_enabled THEN now() END)
 ON CONFLICT(period,category,item_id) DO UPDATE SET enabled=excluded.enabled,approved_art_hash=excluded.approved_art_hash,approved_at=excluded.approved_at;
 INSERT INTO jjack_private.admin_audit(actor_id,action,detail) VALUES(p_actor,'honor_rule_save',jsonb_build_object('period',p_period,'category',p_category,'item_id',p_item,'before',current_state,'after',jsonb_build_object('enabled',p_enabled,'approved_art_hash',artwork)));
 RETURN jsonb_build_object('ok',true);
END $fn$;
REVOKE ALL ON FUNCTION public.jjack_honor_rule_save(uuid,text,text,text,boolean,jsonb,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.jjack_honor_rule_save(uuid,text,text,text,boolean,jsonb,text) TO service_role;
GRANT INSERT(period,category,item_id,enabled,approved_art_hash,approved_at),UPDATE(enabled,approved_art_hash,approved_at) ON jjack_private.honor_item_rules TO service_role;
CREATE OR REPLACE FUNCTION jjack_private.honor_entitlement_preview()
 RETURNS TABLE(account_id uuid, item_id text, transition text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
WITH winners AS (
 SELECT 'monthly'::text period,w.* FROM jjack_private.honor_current_winners('monthly') w
 UNION ALL SELECT 'all'::text,w.* FROM jjack_private.honor_current_winners('all') w
), desired AS (
 SELECT DISTINCT w.account_id,r.item_id FROM winners w
 JOIN jjack_private.honor_item_rules r ON r.period=w.period AND r.category=w.category AND r.enabled
 JOIN jjack_private.catalog c USING(item_id)
 JOIN jjack_private.item_art a USING(item_id)
 WHERE r.approved_art_hash=jjack_private.honor_art_hash(c.item_id) AND NOT c.approved AND c.price=0 AND c.rarity='특별' AND c.item_id <> 'newbie_sparrow_badge' AND a.published IS NOT NULL AND a.published_at IS NOT NULL AND jsonb_typeof(a.published)='object' AND a.published<>'{}'::jsonb
), d AS (
 SELECT coalesce(jsonb_agg(to_jsonb(desired)),'[]'::jsonb) items FROM desired
), e AS (
 SELECT coalesce(jsonb_agg(jsonb_build_object('account_id',x.account_id,'item_id',x.item_id)),'[]'::jsonb) items FROM jjack_private.honor_item_entitlements x
)
SELECT x.* FROM d CROSS JOIN e CROSS JOIN LATERAL jjack_private.honor_entitlement_diff(d.items,e.items) x
$function$;
CREATE OR REPLACE FUNCTION jjack_private.honor_reconcile()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE x record; n integer; removed integer; owned boolean; grants integer:=0; revokes integer:=0; unequips integer:=0; skipped integer:=0;
BEGIN
 IF NOT pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended('jjack-honor-reconcile',0)) THEN
  RETURN jsonb_build_object('ok',true,'status','busy');
 END IF;
 -- Row lock makes an operator's disable update serialize with this transaction.
 PERFORM 1 FROM jjack_private.honor_lifecycle_control WHERE singleton AND enabled FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('ok',true,'status','disabled','granted',0,'revoked',0,'unequipped',0); END IF;
 IF EXISTS(SELECT 1 FROM jjack_private.honor_item_rules r WHERE r.enabled AND (r.approved_art_hash IS NULL OR r.approved_art_hash IS DISTINCT FROM jjack_private.honor_art_hash(r.item_id))) THEN
  RAISE EXCEPTION USING ERRCODE='P0001',MESSAGE='honor artwork approval changed; reconciliation paused';
 END IF;
 FOR x IN SELECT * FROM jjack_private.honor_entitlement_preview() p
          WHERE p.transition IN ('grant','revoke') ORDER BY p.account_id,p.item_id
 LOOP
  PERFORM 1 FROM jjack_private.wallets WHERE account_id=x.account_id FOR UPDATE;
  IF NOT FOUND THEN skipped:=skipped+1; CONTINUE; END IF;
  SELECT EXISTS(SELECT 1 FROM jjack_private.inventory i WHERE i.account_id=x.account_id AND i.item_id=x.item_id) INTO owned;
  IF x.transition='grant' THEN
   IF NOT jjack_private.account_eligible(x.account_id) THEN skipped:=skipped+1; CONTINUE; END IF;
   INSERT INTO jjack_private.honor_item_entitlements(account_id,item_id) VALUES(x.account_id,x.item_id) ON CONFLICT DO NOTHING;
   GET DIAGNOSTICS n=ROW_COUNT;
   IF n=1 THEN
    INSERT INTO jjack_private.honor_item_events(account_id,item_id,action,permanent_owned) VALUES(x.account_id,x.item_id,'grant',owned);
    grants:=grants+1;
   END IF;
  ELSE
   DELETE FROM jjack_private.honor_item_entitlements h WHERE h.account_id=x.account_id AND h.item_id=x.item_id;
   GET DIAGNOSTICS n=ROW_COUNT;
   IF n=1 THEN
    removed:=0;
    IF NOT owned THEN
     UPDATE jjack_private.appearance a SET equipped=coalesce((SELECT jsonb_object_agg(k,v) FROM jsonb_each(a.equipped) e(k,v) WHERE v IS DISTINCT FROM to_jsonb(x.item_id)),'{}'::jsonb),updated_at=now()
     WHERE a.account_id=x.account_id AND EXISTS(SELECT 1 FROM jsonb_each(a.equipped) e(k,v) WHERE v=to_jsonb(x.item_id));
     GET DIAGNOSTICS removed=ROW_COUNT;
    END IF;
    INSERT INTO jjack_private.honor_item_events(account_id,item_id,action,unequipped,permanent_owned) VALUES(x.account_id,x.item_id,'revoke',removed>0,owned);
    revokes:=revokes+1; unequips:=unequips+removed;
   END IF;
  END IF;
 END LOOP;
 RETURN jsonb_build_object('ok',true,'status','complete','granted',grants,'revoked',revokes,'unequipped',unequips,'skipped',skipped);
END $function$;
CREATE OR REPLACE FUNCTION public.jjack_honor_admin(p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.dott_admin_members WHERE user_id=p_actor AND role='owner') THEN
  RAISE EXCEPTION 'Not authorized' USING errcode='42501';
 END IF;
 RETURN jsonb_build_object(
 'ok',true,
 'candidates',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name),'[]'::jsonb) FROM (SELECT c.item_id,c.name,c.slot,jjack_private.honor_art_hash(c.item_id) art_hash,coalesce(a.draft IS NOT NULL,false) has_draft FROM jjack_private.catalog c LEFT JOIN jjack_private.item_art a USING(item_id) WHERE c.rarity='특별' AND c.price=0 AND NOT c.approved AND c.item_id<>'newbie_sparrow_badge') x),
 'rule_history',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC),'[]'::jsonb) FROM (SELECT detail,created_at FROM jjack_private.admin_audit WHERE action='honor_rule_save' ORDER BY created_at DESC LIMIT 50)x),
 'automation',(SELECT to_jsonb(s)-'singleton' FROM jjack_private.honor_run_status s WHERE singleton),
 'enabled',coalesce((SELECT enabled FROM jjack_private.honor_lifecycle_control WHERE singleton),false),
 'winners',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.period,x.category,x.nickname),'[]'::jsonb) FROM (
  SELECT 'monthly'::text period,w.category,w.score,a.nickname FROM jjack_private.honor_current_winners('monthly') w JOIN jjack_private.accounts a ON a.id=w.account_id
  UNION ALL SELECT 'all',w.category,w.score,a.nickname FROM jjack_private.honor_current_winners('all') w JOIN jjack_private.accounts a ON a.id=w.account_id
 ) x),
 'rules',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.period,x.category,x.name),'[]'::jsonb) FROM (
  SELECT r.period,r.category,r.item_id,c.name,r.enabled,r.approved_art_hash,r.approved_at,
  coalesce(r.approved_art_hash=jjack_private.honor_art_hash(c.item_id),false) AS design_ready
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
END $function$;
