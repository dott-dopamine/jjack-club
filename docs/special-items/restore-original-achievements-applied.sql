-- Historical record of production migration verified on 2026-12-15.
-- Not a rerunnable migration. Do not execute against production again.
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
CREATE OR REPLACE FUNCTION jjack_private.special_collection_grant()
RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $function$
BEGIN
 IF EXISTS (SELECT 1 FROM jjack_private.catalog c WHERE c.item_id=NEW.item_id AND c.rarity IN ('일반','희귀','영웅','전설') AND c.price>0) THEN
  PERFORM jjack_private.grant_special_achievements(NEW.account_id);
 END IF;
 RETURN NEW;
END $function$;
REVOKE ALL ON FUNCTION jjack_private.special_collection_grant() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION jjack_private.special_collection_grant() TO service_role;
CREATE TRIGGER jjack_special_collection_grant AFTER INSERT ON jjack_private.inventory FOR EACH ROW EXECUTE FUNCTION jjack_private.special_collection_grant();
SELECT cron.schedule('jjack-dott-anniversary-daily','0 15 * * *','SELECT jjack_private.grant_dott_anniversary_daily()');
-- Production backfill completed; duplicate rerun verified unchanged.
