# 승리의 월계 날개망토 앞면 개선 — 2026-12-17 KST

## 상태: 운영 공개 완료 (revision 6) · 정기 명예 정산 검증 통과

아래 작업실 보고와 공개 차단 사유는 revision 5 임시 저장 당시의 이력이며, 최종 처리 결과는 문서 하단 참조.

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


## 총괄방 최종 처리 — 2026-12-17 KST

**운영 공개 완료**: 13:09:31 KST, revision 5 임시 저장 디자인을 기존 작업실 공개 함수로 승격하여 revision 6 공개. 새 이미지 업로드/삭제 없이 승인된 V3 참조만 공개했다.

- 공개 전 검증: revision 5 정확한 draft/published JSON, 기존 revision 4 공개 및 revision 5 저장 이력, owner 승인자, V3 stored_valid 및 backup_ready, 상품 메타데이터, 기존 월간·누적 wins 2개 규칙 및 기존 해시 일치 확인.
- 단일 DB 트랜잭션에서 정기 실행 및 재정산 advisory lock을 기존 순서로 획득하고 lifecycle 및 대상 상품/디자인/규칙 행을 잠근 뒤 기존 `jjack_art_admin(...,'publish',...,5)` 호출. 기존 2개 규칙에 대해서만 `approved_art_hash`, `approved_at` 갱신. 보상 규칙 API의 live_locked 보호 정책 또는 lifecycle 설정은 변경하지 않았다. 실패 시 전부 롤백하도록 모든 조건을 검사했다.
- 기존 해시: `8bd799a55fefa6b818633fe8d4507ef7` → 신규 해시: `62e2ee9dfb30cb078b5632d785dfe944`. 공개본, monthly/wins, all/wins 세 해시 일치.
- 공개 이력 v6 및 기존 v4/v5 보존; 관리자 audit art_publish 1건 및 honor_rule_save 2건 같은 시각 기록. 감사 항목에 총괄 승인 동시 공개 출처를 명시.
- 커밋 전후 DB 내부 체크섬 비교: 회원, 씨앗 지갑, 원장, 보유 상품, 착용 상태, 명예 착용권·이벤트·월별 기록, 기타 상품 메타/보상 규칙 및 전체 착용권 preview 동일. 대상 상품명/카테고리/등급/가격/판매여부 동일. 다른 디자인 수정 없음.
- 커밋 후 독립 DB 재조회: revision 6, draft NULL, front SHA-256 참조 `aabb0e13295dc41fa70d0ed5d860da4b6cc524c22f24237eaf62105b3e8f6cb8.webp`, back 기존 참조 그대로. stored_valid 및 backup_ready 모두 true. 명예 lifecycle enabled, 활성 규칙 12개 중 해시 불일치 0건, 대상 착용권 1건 유지, 전체 entitlement preview keep 8건.
- 13:10 KST 실제 정기 명예 정산: complete, granted 0 / revoked 0 / unequipped 0 / skipped 0, 연속 실패 0, dirty revisions 모두 처리됨. 강제 정산·수동 회원 데이터 수정 미실시.
- 서비스 코드/UI 변경 없음. 회원용 DB 함수가 공개본을 읽는 경로 확인. 실제 회원 계정으로 PC/모바일 옷장 착용 화면을 추가 접속하여 확인하지 않았으며, 기존 의상작업실 PC/모바일 크기 미리보기 검증 결과를 유지. 실기기 검수 미실시.
