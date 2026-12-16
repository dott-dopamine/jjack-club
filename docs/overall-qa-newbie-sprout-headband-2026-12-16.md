# 새내기 새싹 머리띠 — 지급 조건 변경 및 종합 검수 (2026-12-16 KST)

## 결정 및 적용
- 제이 승인: 온라인 대전 10회 → 5회 정상 완료. 기존 ID `newbie_sparrow_badge` 유지.
- 현행 `special_online_count`의 distinct game_id, kind=online, outcome=win/loss/draw 기준 유지. 연습 제외, CPU 혼합/다회전 집계 정책 변경 없음.
- 디자인·상품명·카테고리·가격·승인·Storage 변경 없음. 기존 catalog: 새내기 새싹 머리띠, hat, 특별, 0씨앗, 일반 판매 제외, 공개 revision 4.
- Supabase migration `20261216042500_newbie_sprout_headband_five_completions` 성공. `special_achievement_status`의 첫 번째 항목만 수정; 기존 자동 지급 트리거 및 유니크 키 유지.
- 소급 대상은 기존 자격 기준을 충족하는 승인된 활성 실회원, 5회 이상, CPU/테스트 계정 제외, 미보유자만. 다른 업적에 일괄 지급 함수를 호출하지 않고 대상 상품만 INSERT ON CONFLICT DO NOTHING.
- 소급 전 자격 회원 전체 5명, 5회 이상 대상 2명, 보유 0명. 소급 후 지급 대상 2명·보유 2명·미지급 0명·5회 미만 보유 0명.
- 기존 accessory 슬롯에 해당 아이템을 착용한 회원 0명. 기존 코디 수정 필요 없음.

## 검증
- 마이그레이션 내 롤백되는 격리 QA 계정: 온라인 4회+연습 1회 진행률 4/5 및 미지급; 5번째 온라인 결과 INSERT 트리거로 1개 자동 지급; 반복 지급 호출 후 1개 유지.
- 실제 DB 회원용 economy portal 함수를 QA 세션으로 실행: 상품명, hat, 특별, 구매 불가, 조건 5회, 진행률 4/5→5/5; 일반구매 거부; 액세서리와 hat 동시 착용, 잘못된 acc 슬롯 착용 거부; 지갑/원장 불변. QA 계정·세션·결과·아이템·코디 모두 서브트랜잭션 롤백.
- 운영 지급 후 QA 계정 잔류 0. 지갑, 원장, 기타 상품 보유, catalog, appearance 전체 해시 변경 전후 일치.
- 나머지 업적 1주년, 도감 완성, 50종 수집, 300회 완주 규칙 유지.
- Supabase 보안 Advisor 항목/건수 전후 동일; 기존 공유 DOTT 보안 권고는 별도 검토, 신규 변경된 함수 관련 권고 없음.
- main index.html은 회원 API의 condition/target/progress 및 slot 값을 사용하므로 수정할 필요 없음. 실제 운영 Chrome 관리자 작업실 목록 새로고침 후 '모자 · 새내기 새싹 머리띠', '특별 디자인 승인 · 업적 지급 활성 · 판매 제외', '업적 전용 · 판매 불가' 확인.

## 미완료 / 종합 검수 이관
- 현재 회원 브라우저 탭은 로그인 화면. 실제 회원의 방앗간 카드 화면 및 시각적 장착 겹침 검증은 로그인 가능한 세션에서 수행. DB 회원용 API와 착용 서버 저장 동작은 위 격리 QA에서 검증했으나 실제 HTTP, 실제 회원 코디 변경 및 물리 iOS/Android/iPadOS/PC 검증은 하지 않음.
- UI 코드/상품/Storage 추가 변경 없음. 기존 QA 브랜치 임의 병합 없음.
