-- DRAFT ONLY: do not execute until live function definitions and catalog schema
-- are verified. Supabase access failed on 2026-12-15.
-- Replace the erroneous status mapping, without altering general mission progress,
-- honor rules, published art, existing inventory, or seed balances.
-- Existing grant_special_achievements must be verified to require target > 0
-- AND progress >= target before applying. NULL targets fail closed.
-- DOT.T source confirmed in docs/admin-homonym-registration.sql; verify live schema.
-- Existing server records UI maps category='yaku' to 족보·행동. Draft uses that
-- entire category and its existing completed_at status; verify intended scope/live rows.
-- Collection uses the existing purchased-product mission definition (non-special,
-- positive price, distinct item IDs); verify this is the intended 50-item scope.
BEGIN;
CREATE OR REPLACE FUNCTION jjack_private.special_achievement_status(p_account uuid)
RETURNS TABLE(item_id text, condition_text text, target integer, progress bigint)
LANGUAGE sql STABLE SET search_path TO '' AS $function$
 SELECT 'newbie_sparrow_badge'::text,'온라인 대전 10회 정상 완료'::text,10,
        least(10::bigint,jjack_private.special_online_count(p_account))
 UNION ALL
 SELECT 'elder_sparrow_staff','도파민 가입 1주년',1,
        CASE WHEN EXISTS (
          SELECT 1 FROM jjack_private.accounts a
          JOIN public.attendance_members m ON m.id=a.dott_member_id
          WHERE a.id=p_account AND NOT a.is_test
            AND m.member_status='active' AND m.joined_at IS NOT NULL
            AND (m.joined_at::date + interval '1 year')::date
                <= (now() AT TIME ZONE 'Asia/Seoul')::date
        ) THEN 1::bigint ELSE 0::bigint END
 UNION ALL
 SELECT 'sparrow_doctor_cap','족보 도감 완성',count(*)::integer,
        count(*) FILTER (WHERE p.completed_at IS NOT NULL)
 FROM jjack_private.mission_catalog m
 LEFT JOIN jjack_private.mission_progress p
   ON p.account_id=p_account AND p.mission_id=m.mission_id
 WHERE m.category='yaku'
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
-- Daily anniversary catch-up, including members who have not logged in today.
-- Only grant the staff; preserve other reward and honor rules.
CREATE OR REPLACE FUNCTION jjack_private.grant_dott_anniversary_daily()
RETURNS void LANGUAGE sql SET search_path TO '' AS $function$
 INSERT INTO jjack_private.inventory(account_id,item_id)
 SELECT a.id,c.item_id
 FROM jjack_private.accounts a
 JOIN public.attendance_members m ON m.id=a.dott_member_id
 JOIN jjack_private.catalog c ON c.item_id='elder_sparrow_staff' AND c.rarity='특별'
 JOIN jjack_private.item_art art ON art.item_id=c.item_id AND art.published IS NOT NULL
 WHERE NOT a.is_test AND m.member_status='active' AND m.joined_at IS NOT NULL
   AND (m.joined_at::date + interval '1 year')::date <= (now() AT TIME ZONE 'Asia/Seoul')::date
   AND jjack_private.account_eligible(a.id) AND NOT jjack_private.cpu_is_agent(a.id)
   AND NOT EXISTS (SELECT 1 FROM jjack_private.honor_item_rules h WHERE h.item_id=c.item_id)
   AND NOT EXISTS (SELECT 1 FROM jjack_private.inventory i WHERE i.account_id=a.id AND i.item_id=c.item_id)
 ON CONFLICT DO NOTHING;
$function$;
REVOKE ALL ON FUNCTION jjack_private.grant_dott_anniversary_daily() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION jjack_private.grant_dott_anniversary_daily() TO service_role;
COMMIT;
-- AFTER live-schema and rollback tests, run the daily function once to catch up.
-- SELECT jjack_private.grant_dott_anniversary_daily();
-- Verify pg_cron is enabled and cron.timezone is UTC/GMT before creating this job.
-- The date predicate itself always uses Asia/Seoul.
-- SELECT cron.schedule('jjack-dott-anniversary-daily','0 15 * * *',
--   'SELECT jjack_private.grant_dott_anniversary_daily()');
-- Inspect cron.job and job_run_details after deployment. If scheduler timezone
-- differs, choose its equivalent of midnight KST; do not alter global timezone.
-- Before production execution: inspect current function ACL/body, callers, and
-- special_online_count (normal online completion, excluding practice/cancel).
-- Run rollback-only boundary tests for 9/10, 49/50, 299/300, duplicate prevention,
-- and ensure an empty yaku catalog (target=0) cannot grant. Check sufficient collectible catalog
-- supply and agree on counting policy before opening wings.
-- Audit previously granted copies separately; never delete or revoke automatically.
-- Verify the anniversary source against live data, including before/on/after anniversary,
-- leap day (calendar-year interval yields Feb 28), missing dates, same-name members,
-- test accounts, and duplicate prevention. Verify yaku category scope and tests for
-- missing progress, all completed, and empty catalog; reward claims not required.
-- Never substitute other gameplay milestones.
-- No automatic backfill in this draft.
