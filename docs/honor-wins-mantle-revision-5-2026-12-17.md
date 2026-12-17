# 승리의 월계 날개망토 앞면 개선 — 2026-12-17 KST

## 상태: 제이 디자인 시안 승인, 작업실 V3 임시 저장 완료, 운영 공개 보류

- 상품: `honor_wins_mantle` / 승리의 월계 날개망토 / clothes / 특별 / price 0 / sale approved=false.
- 수정 사유: v4 앞면이 갈색 날개 끝을 감싸지 못하여 가슴 장식처럼 보임. 기존 참새 원본, 뒷면 망토, 월계수·보석·금장 모티프 유지. 길고 둥근 앞면 망토를 새로 제작해 원본에 합성, 제이 시안 승인 후 실제 대표 관리자 작업실에서 앞면 파일 교체.
- 정식 작업실의 일반 임시 저장(V3) 경로 사용. 응답: "V3 임시 저장 완료 · 이미지 이중 백업 확인 · 판매 상태 유지". 새로고침으로 서버 재조회하고 같은 좌표/착용 결과 확인.
- 원본 디자인 생성 1774×887px; 투명 여백을 정리한 1758×848px 원본 및 업로드 PNG 960×463px 보존. 실제 작업실 저장 파츠 512×247 RGBA WebP, 34,882 bytes. 서버에서 다시 읽은 SVG 앞면 데이터 이미지의 SHA-256이 아래 V3 파일과 정확히 일치함.
- v5 draft front pos [6,73,144,63], placement free, enabled true, aabb0e13295dc41fa70d0ed5d860da4b6cc524c22f24237eaf62105b3e8f6cb8.webp; back unchanged [-4,32,164,111.651], 58,162 bytes, 7c7df0162914460e6175292c39a3664f93916d8b4df5ea099cfbd1d8ff65b86f.webp.
- v5 draft legacy_hash: 62e2ee9dfb30cb078b5632d785dfe944; V3 stored_valid and backup_ready true. History v5 save has matching draft and published; v4 history retained. v4 published legacy_hash unchanged 8bd799a55fefa6b818633fe8d4507ef7. Catalog ID/name/category/rarity/price/sale unchanged.
- Real owner desktop workshop reload: PC and mobile profile-sized previews rendered; no front/back overlap or visible arm-tip issue in default sparrow. Physical iPhone Safari / Android Chrome not tested. No member-facing publication or equipment check.
- No application code, policy, account, seed ledger, inventory, honor rule, entitlement or other item changes.

## 공개 차단 사유 — 총괄/관리사무소 협의 필요

- Existing enabled rules: monthly/wins and all/wins both reference this item and approve the v4 exact artwork hash (both match current publication). Existing wear rights count 1 at pre/post draft checks. Honor lifecycle enabled=true.
- `jjack_private.honor_reconcile` aborts on any enabled rule with a mismatched approved_art_hash. A normal workshop publish alone changes the published artwork hash and would leave the two enabled honor rules mismatched. This could block honor reconciliation beyond this item. `public.jjack_honor_rule_save` returns live_locked when honor lifecycle is active, so ordinary sequential publish + rule approval is unsafe.
- Do not click 저장본 디자인 승인 or directly bypass live_locked. Before public artwork revision, coordinate an approved management-side atomic replacement with both linked rules' art approval fingerprints synchronized to the exact new published hash, existing scheduled/reconcile lock discipline and history/audit preserved; keep rules enabled/period/category/item, entitlements, lifecycle status and catalog/sale unchanged. Validate revision, V3 backup readiness, both hashes, overall honor consistency and no entitlement changes. If any assertion fails, rollback without exposing a mixed state.
- Until then keep the v5 saved draft, existing v4 public artwork and all rules unchanged.
