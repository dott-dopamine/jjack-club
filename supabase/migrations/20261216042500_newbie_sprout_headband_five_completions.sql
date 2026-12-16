-- Newbie sprout headband: 5 normal online completions. Retain the legacy item_id.
CREATE OR REPLACE FUNCTION jjack_private.special_achievement_status(p_account uuid)
 RETURNS TABLE(item_id text, condition_text text, target integer, progress bigint)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT 'newbie_sparrow_badge'::text,'온라인 대전 5회 정상 완료'::text,5,
        least(5::bigint,jjack_private.special_online_count(p_account))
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
DO $qa$
DECLARE
 aid uuid := gen_random_uuid();
 suffix text := substr(replace(aid::text,'-',''),1,10);
 tok text := replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-','');
 product constant text := 'newbie_sparrow_badge';
 accessory text;
 card jsonb;
 response jsonb;
BEGIN
 BEGIN
  INSERT INTO jjack_private.accounts(id,nickname,password_hash,status,is_test,test_login_name)
  VALUES(aid,'QA-sprout-'||suffix,'disabled-fixture','approved',true,'테스트-'||suffix);
  INSERT INTO jjack_private.wallets(account_id,balance) VALUES(aid,0);
  INSERT INTO jjack_private.sessions(token_hash,account_id,expires_at)
  VALUES(encode(extensions.digest(tok,'sha256'),'hex'),aid,now()+interval '5 minutes');
  INSERT INTO jjack_private.game_results(game_id,account_id,kind,mode,outcome,score,assist)
  SELECT gen_random_uuid(),aid,'online','base','draw',0,false FROM generate_series(1,4);
  INSERT INTO jjack_private.game_results(game_id,account_id,kind,mode,outcome,score,assist)
  VALUES(gen_random_uuid(),aid,'practice','base','draw',0,false);
  SELECT x INTO card FROM jsonb_array_elements(public.jjack_economy_portal('catalog',tok)->'items') x WHERE x->>'id'=product;
  IF card IS NULL OR card->>'name'<>'새내기 새싹 머리띠' OR card->>'slot'<>'hat' OR card->>'condition'<>'온라인 대전 5회 정상 완료' OR (card->>'target')::int<>5 OR (card->>'progress')::int<>4 OR card->>'special'<>'true' OR card->>'available'<>'false' OR EXISTS(SELECT 1 FROM jjack_private.inventory WHERE account_id=aid AND item_id=product)
  THEN RAISE EXCEPTION 'QA: catalog or 4-completion non-grant failed'; END IF;
  response:=public.jjack_economy_portal('buy',tok,product,'0');
  IF response->>'code' IS DISTINCT FROM 'not_for_sale' THEN RAISE EXCEPTION 'QA: special sale not blocked'; END IF;
  INSERT INTO jjack_private.game_results(game_id,account_id,kind,mode,outcome,score,assist)
  VALUES(gen_random_uuid(),aid,'online','base','draw',0,false);
  IF (SELECT count(*) FROM jjack_private.inventory WHERE account_id=aid AND item_id=product)<>1 THEN RAISE EXCEPTION 'QA: fifth completion did not auto grant'; END IF;
  SELECT x INTO card FROM jsonb_array_elements(public.jjack_economy_portal('catalog',tok)->'items') x WHERE x->>'id'=product;
  IF (card->>'progress')::int IS DISTINCT FROM 5 THEN RAISE EXCEPTION 'QA: 5/5 progress failed'; END IF;
  PERFORM jjack_private.grant_special_achievements(aid);
  PERFORM jjack_private.grant_special_achievements(aid);
  IF (SELECT count(*) FROM jjack_private.inventory WHERE account_id=aid AND item_id=product)<>1 THEN RAISE EXCEPTION 'QA: duplicate grant'; END IF;
  SELECT item_id INTO STRICT accessory FROM jjack_private.catalog WHERE slot='acc' AND rarity IN ('일반','희귀') AND approved ORDER BY item_id LIMIT 1;
  INSERT INTO jjack_private.inventory(account_id,item_id) VALUES(aid,accessory);
  response:=public.jjack_economy_portal('equip',tok,accessory,'acc');
  IF response->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'QA: accessory equip'; END IF;
  response:=public.jjack_economy_portal('equip',tok,product,'hat');
  IF response->>'ok' IS DISTINCT FROM 'true' OR response->'equipped'->>'hat' IS DISTINCT FROM product OR response->'equipped'->>'acc' IS DISTINCT FROM accessory THEN RAISE EXCEPTION 'QA: concurrent hat and accessory equip'; END IF;
  response:=public.jjack_economy_portal('equip',tok,product,'acc');
  IF response->>'code' IS DISTINCT FROM 'not_owned' THEN RAISE EXCEPTION 'QA: wrong slot permitted'; END IF;
  IF (SELECT balance FROM jjack_private.wallets WHERE account_id=aid)<>0 OR EXISTS(SELECT 1 FROM jjack_private.seed_ledger WHERE account_id=aid) THEN RAISE EXCEPTION 'QA: seeds changed'; END IF;
  RAISE EXCEPTION USING ERRCODE='P9001',MESSAGE='QA checks passed; rollback fixture';
 EXCEPTION WHEN SQLSTATE 'P9001' THEN
  NULL;
 END;
 IF EXISTS(SELECT 1 FROM jjack_private.accounts WHERE id=aid) THEN RAISE EXCEPTION 'QA fixture remained'; END IF;
END $qa$;
-- Only the approved, published newbie item; never grant unrelated rewards.
INSERT INTO jjack_private.inventory(account_id,item_id)
SELECT a.id,c.item_id
FROM jjack_private.accounts a
JOIN jjack_private.catalog c ON c.item_id='newbie_sparrow_badge'
JOIN jjack_private.item_art art ON art.item_id=c.item_id
WHERE NOT a.is_test AND jjack_private.account_eligible(a.id)
 AND NOT jjack_private.cpu_is_agent(a.id)
 AND c.slot='hat' AND c.rarity='특별' AND c.price=0 AND NOT c.approved
 AND art.published IS NOT NULL
 AND jjack_private.special_online_count(a.id)>=5
 AND NOT EXISTS(SELECT 1 FROM jjack_private.honor_item_rules h WHERE h.item_id=c.item_id)
 AND NOT EXISTS(SELECT 1 FROM jjack_private.inventory i WHERE i.account_id=a.id AND i.item_id=c.item_id)
ON CONFLICT (account_id,item_id) DO NOTHING;
