-- DRAFT ONLY: do not execute until live function definitions and catalog schema
-- are verified. Supabase access failed on 2026-12-15.
-- Replace the erroneous status mapping, without altering general mission progress,
-- honor rules, published art, existing inventory, or seed balances.
-- Existing grant_special_achievements must be verified to require target > 0
-- AND progress >= target before applying. NULL targets fail closed.
-- DOT.T membership source and completed-yaku-catalog metric are still unverified.
-- Collection uses the existing purchased-product mission definition (non-special,
-- positive price, distinct item IDs); verify this is the intended 50-item scope.
BEGIN;
CREATE OR REPLACE FUNCTION jjack_private.special_achievement_status(p_account uuid)
RETURNS TABLE(item_id text, condition_text text, target integer, progress bigint)
LANGUAGE sql STABLE SET search_path TO '' AS $function$
 SELECT 'newbie_sparrow_badge'::text,'온라인 대전 10회 정상 완료'::text,10,
        least(10::bigint,jjack_private.special_online_count(p_account))
 UNION ALL
 SELECT 'elder_sparrow_staff','도파민 가입 1주년',NULL::integer,NULL::bigint
 UNION ALL
 SELECT 'sparrow_doctor_cap','족보 도감 완성',NULL::integer,NULL::bigint
 UNION ALL
 SELECT 'rainbow_crystal_wings','상품 50종 수집',50,
        least(50::bigint,(SELECT count(DISTINCT i.item_id)
         FROM jjack_private.inventory i
         JOIN jjack_private.catalog c ON c.item_id=i.item_id
         WHERE i.account_id=p_account
           AND c.rarity IN ('일반','희귀','영웅','전설') AND c.price>0))
 UNION ALL
 SELECT 'sacred_tree_legendary_forest','온라인 대전 300회 완주',300,
        least(300::bigint,jjack_private.special_online_count(p_account));
$function$;
REVOKE ALL ON FUNCTION jjack_private.special_achievement_status(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION jjack_private.special_achievement_status(uuid) TO service_role;
COMMIT;
-- Before production execution: inspect current function ACL/body, callers, and
-- special_online_count (normal online completion, excluding practice/cancel).
-- Run rollback-only boundary tests for 9/10, 49/50, 299/300, duplicate prevention,
-- and ensure unresolved rules cannot grant. Check sufficient collectible catalog
-- supply and agree on counting policy before opening wings.
-- Audit previously granted copies separately; never delete or revoke automatically.
-- Implement verified DOT.T anniversary and yaku catalog completion before enabling
-- those two awards; never substitute other gameplay milestones.
-- No automatic backfill in this draft.
