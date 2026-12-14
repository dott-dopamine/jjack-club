-- Applied migration: jjack_honor_item_lifecycle_disabled (20261214215359)
-- Honor item lifecycle. Activation is intentionally OFF; no scheduler is installed.
CREATE TABLE IF NOT EXISTS jjack_private.honor_lifecycle_control (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
 enabled boolean NOT NULL DEFAULT false
);
ALTER TABLE jjack_private.honor_lifecycle_control ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON jjack_private.honor_lifecycle_control FROM PUBLIC,anon,authenticated;
INSERT INTO jjack_private.honor_lifecycle_control(singleton,enabled) VALUES(true,false) ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS jjack_private.honor_item_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 account_id uuid NOT NULL,
 item_id text NOT NULL,
 action text NOT NULL CHECK(action IN ('grant','revoke')),
 unequipped boolean NOT NULL DEFAULT false,
 permanent_owned boolean NOT NULL DEFAULT false,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE jjack_private.honor_item_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON jjack_private.honor_item_events FROM PUBLIC,anon,authenticated;
GRANT SELECT ON jjack_private.honor_item_events TO service_role;

CREATE OR REPLACE FUNCTION jjack_private.honor_has_wear_right(p_account uuid,p_item text)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO '' AS $fn$
SELECT EXISTS(
 SELECT 1 FROM jjack_private.honor_item_entitlements h
 JOIN jjack_private.catalog c USING(item_id)
 JOIN jjack_private.item_art a USING(item_id)
 WHERE h.account_id=p_account AND h.item_id=p_item
 AND c.approved AND c.price=0 AND c.rarity='특별' AND a.published IS NOT NULL
)
$fn$;
REVOKE ALL ON FUNCTION jjack_private.honor_has_wear_right(uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION jjack_private.honor_has_wear_right(uuid,text) TO service_role;

-- Preserve existing economy API shape. Temporary rights are not permanent inventory rows.
CREATE OR REPLACE FUNCTION jjack_private.economy_snapshot(p_account uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select jsonb_build_object('ok',true,'balance',w.balance,'inventory',coalesce((select jsonb_agg(i.item_id order by i.item_id) from (select item_id from jjack_private.inventory where account_id=p_account union select h.item_id from jjack_private.honor_item_entitlements h where h.account_id=p_account and jjack_private.honor_has_wear_right(p_account,h.item_id)) i),'[]'::jsonb),'equipped',coalesce(a.equipped,'{}'::jsonb))
 from jjack_private.wallets w left join jjack_private.appearance a on a.account_id=w.account_id where w.account_id=p_account
$function$;
CREATE OR REPLACE FUNCTION jjack_private.set_equipped(p_account uuid, p_slot text, p_item text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 if not jjack_private.account_eligible(p_account) then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
 if p_slot is null or p_slot not in ('hat','acc','clothes','bg','eyes','color') then return jsonb_build_object('ok',false,'code','invalid'); end if;
 perform 1 from jjack_private.wallets where account_id=p_account for update;
 if not found then return jsonb_build_object('ok',false,'code','session_invalid'); end if;
 if p_item is not null and not exists(select 1 from jjack_private.catalog c where c.item_id=p_item and c.slot=p_slot and (exists(select 1 from jjack_private.inventory i where i.account_id=p_account and i.item_id=p_item) or jjack_private.honor_has_wear_right(p_account,p_item))) then return jsonb_build_object('ok',false,'code','not_owned'); end if;
 insert into jjack_private.appearance(account_id) values(p_account) on conflict do nothing;
 update jjack_private.appearance set equipped=case when p_item is null then equipped-p_slot else jsonb_set(equipped,array[p_slot],to_jsonb(p_item),true) end,updated_at=now() where account_id=p_account;
 return jjack_private.economy_snapshot(p_account);
end; $function$;

-- The same wallet row lock as set_equipped serializes an entitlement change with equipping.
-- One transaction for grants/revokes/audit; any failure rolls back the whole run.
CREATE OR REPLACE FUNCTION jjack_private.honor_reconcile()
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' AS $fn$
DECLARE x record; n integer; removed integer; owned boolean; grants integer:=0; revokes integer:=0; unequips integer:=0; skipped integer:=0;
BEGIN
 IF NOT pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended('jjack-honor-reconcile',0)) THEN
  RETURN jsonb_build_object('ok',true,'status','busy');
 END IF;
 -- Row lock makes an operator's disable update serialize with this transaction.
 PERFORM 1 FROM jjack_private.honor_lifecycle_control WHERE singleton AND enabled FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('ok',true,'status','disabled','granted',0,'revoked',0,'unequipped',0); END IF;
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
END $fn$;
REVOKE ALL ON FUNCTION jjack_private.honor_reconcile() FROM PUBLIC,anon,authenticated;
-- Owner/cron only: service_role cannot run or enable the lifecycle until explicitly provisioned.
REVOKE ALL ON FUNCTION jjack_private.honor_reconcile() FROM service_role;
REVOKE ALL ON jjack_private.honor_lifecycle_control FROM service_role;

-- Applied migration: jjack_honor_special_art_gate (20261214215435)
-- catalog.approved means sale approval; special items must remain not for sale.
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
 WHERE NOT c.approved AND c.price=0 AND c.rarity='특별' AND c.item_id <> 'newbie_sparrow_badge' AND a.published IS NOT NULL AND a.published_at IS NOT NULL AND jsonb_typeof(a.published)='object' AND a.published<>'{}'::jsonb
), d AS (
 SELECT coalesce(jsonb_agg(to_jsonb(desired)),'[]'::jsonb) items FROM desired
), e AS (
 SELECT coalesce(jsonb_agg(jsonb_build_object('account_id',x.account_id,'item_id',x.item_id)),'[]'::jsonb) items FROM jjack_private.honor_item_entitlements x
)
SELECT x.* FROM d CROSS JOIN e CROSS JOIN LATERAL jjack_private.honor_entitlement_diff(d.items,e.items) x
$function$;

CREATE OR REPLACE FUNCTION jjack_private.honor_has_wear_right(p_account uuid, p_item text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
SELECT EXISTS(
 SELECT 1 FROM jjack_private.honor_item_entitlements h
 JOIN jjack_private.catalog c USING(item_id)
 JOIN jjack_private.item_art a USING(item_id)
 WHERE h.account_id=p_account AND h.item_id=p_item
 AND NOT c.approved AND c.price=0 AND c.rarity='특별' AND c.item_id <> 'newbie_sparrow_badge' AND a.published IS NOT NULL AND a.published_at IS NOT NULL AND jsonb_typeof(a.published)='object' AND a.published<>'{}'::jsonb
)
$function$;
