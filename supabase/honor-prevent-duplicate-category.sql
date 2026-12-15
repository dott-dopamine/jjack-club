-- Enforce one active reward per period/category; preserve old disabled mappings and all audit history.
CREATE UNIQUE INDEX IF NOT EXISTS honor_one_active_reward_per_category ON jjack_private.honor_item_rules(period,category) WHERE enabled;
CREATE OR REPLACE FUNCTION public.jjack_honor_rule_save(p_actor uuid, p_period text, p_category text, p_item text, p_enabled boolean, p_expected jsonb, p_art_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
 IF current_state='null'::jsonb AND EXISTS(SELECT 1 FROM jjack_private.honor_item_rules WHERE period=p_period AND category=p_category) THEN RETURN jsonb_build_object('ok',false,'code','duplicate_category'); END IF;
 IF p_enabled AND EXISTS(SELECT 1 FROM jjack_private.honor_item_rules WHERE period=p_period AND category=p_category AND item_id<>p_item AND enabled) THEN RETURN jsonb_build_object('ok',false,'code','duplicate_category'); END IF;
 IF p_enabled THEN
  artwork:=jjack_private.honor_art_hash(p_item);
  IF artwork IS NULL OR artwork IS DISTINCT FROM p_art_hash OR EXISTS(SELECT 1 FROM jjack_private.item_art WHERE item_id=p_item AND draft IS NOT NULL) THEN RETURN jsonb_build_object('ok',false,'code','design_required'); END IF;
 END IF;
 IF current_state=jsonb_build_object('enabled',p_enabled,'approved_art_hash',artwork) THEN RETURN jsonb_build_object('ok',true,'unchanged',true); END IF;
 INSERT INTO jjack_private.honor_item_rules(period,category,item_id,enabled,approved_art_hash,approved_at) VALUES(p_period,p_category,p_item,p_enabled,artwork,CASE WHEN p_enabled THEN now() END)
 ON CONFLICT(period,category,item_id) DO UPDATE SET enabled=excluded.enabled,approved_art_hash=excluded.approved_art_hash,approved_at=excluded.approved_at;
 INSERT INTO jjack_private.admin_audit(actor_id,action,detail) VALUES(p_actor,'honor_rule_save',jsonb_build_object('period',p_period,'category',p_category,'item_id',p_item,'before',current_state,'after',jsonb_build_object('enabled',p_enabled,'approved_art_hash',artwork)));
 RETURN jsonb_build_object('ok',true);
END $function$;
