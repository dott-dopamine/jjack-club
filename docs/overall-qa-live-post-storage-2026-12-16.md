# 총괄 운영/Storage 전환 후 통합 검수 — 2026-12-16 KST

## 실제 배포/서비스
- 시작 기준 main 4dfc263f9154da39f0a77c886465a7c7f7f2e7fc. 작업 중 관리사무소의 전환 완료/QA 문서 추가 확인. 서비스 index.html 및 economy-admin-pages.js 변경 없음.
- Supabase 프로젝트 ACTIVE_HEALTHY, SQL read-only query 정상. 직접 운영 HTTPS 200 및 Git blob SHA 일치: index.html 37d79ba7af89c122dc2804cbd7e5281143f497d5; 실제 HTML에 참조된 동일 출처 외부 JS 1개 economy-admin-pages.js?v=20261215-honor-dedup 92da3a11c7d91a301bbee2ba98cb1cfaaa792a76. JS 구문 통과. 독립 runner workflow b43923827b381418c79de14355ec2fe2c1893e0f, run 49690150633 success; 실제 HTML 및 JS byte parity, JS SHA256 2db290820419de6a2c3efe96b78920aa33a5694368b2d393811dbada817bf77e.
- 실제 cloud Chrome에서 가오픈 상태 정상 및 로그인 입력 활성, 회원/관리사무소 탭 전환 확인. 로컬 Chromium 실행 파일 누락으로 별도 browser/CI 사용. 회원 보안 로그인 입력은 클라이언트 검증에서 중단('입력 정보와 비밀번호 확인을 확인해 주세요.'; 닉네임 비공란 및 4~8자 비밀번호 제약). 서버 인증 성공, 세션 유지, 새로고침 깜빡임, 착용 미리보기/명예 실제 렌더링 및 로딩 타이밍은 미검증. 암호/토큰 수집이나 우회 없음.

## 전체 전환 후 운영 DB 읽기 전용 검수
- 카탈로그 49, 공개 디자인 36, 인벤토리 22, 씨앗 합계 4295, 원장 121, 전체 전적 21, 공식 전적 16(honor_rankings와 동일한 공식 대전 조건), 활성 명예 규칙 12. 카탈로그 지문 d813388899213b95760db2ac457c8fb1 및 인벤토리 지문 25958540a0a7ad3e928db1843a1ee2b5 이전과 정확히 동일.
- 36/36 published V3 valid 및 기존 동일 revision 원본 history md5 일치; history 122, primary verified 74, backup verified 74. current art logical published JSON 13633 bytes (전환 전 관리사무소 기록 2563389 bytes, 99.47% 감소; physical allocation/실제 로딩 속도와 구별).
- 지갑/원장 차이, 중복 원장, 고아 인벤토리, 실제 승인 회원 특별 업적 자격/보유 불일치, 활성 명예 승인 이미지 해시 불일치, 최근 1h cron 실패 전부 0. honor entitlement/events 0, honor_run_status last_success_at null (첫 지급/회수 실제 실행 검수 미완료).
- 기존 디자인/회원/정책/경제/DB 변경 없음.

## 통합 자동 회귀
- 첫 전환 후 최신 통합 run 49690334386 attempt 1: shop/honor success, game 1440x900 online discard tile 44 hand 이동 약 9px 실패. 동일 서비스 소스, attempt 2 all success. 관리사무소가 실행한 49686033906 attempt 2도 all success.
- 테스트 코드 분석: 온라인 geometry 단계에서 matchFixture 미지정시 1200ms 자동 list poll이 qa_blocked 반환, 오류 메시지 표시 및 중심 grid 자동 row 높이 변화 가능. 이 환경 race는 실패 로그의 기하학 변동과 일치하지만 해당 첫 실패 순간 message 값은 기존 로그에 기록되지 않아 원인 확증은 아님.
- tests/shared-match-browser.cjs만 변경: layout fixture의 list 요청 ok/no-op 응답, 명시적인 list 호출 관찰, geometry 측정 notice/gridRows 로그와 예기치 않은 오류 notice 검증 추가. 실제 fixture 연결 복구/stale/CPU 및 기존 1px geometry 허용 오차 유지. 첫 보완은 wrapper가 반환값을 전달하지 않아 실패 (49691684296/49691664731), 다음 수정에서 실제 poll 카운트/화면 안내로 검사. 최종 test commit 400d57a7e3542dc97c8e7083131e4264714fc467. 통합 workflow는 해당 테스트 및 V3 전환 완료 문서 변경 시 실행되도록 추가.
- 개별 게임 49691852755 success (12 viewport, 5인 CPU mixed, 연결 복구), 통합 49691852834 attempt 2 success: game, shop, honor 모두 success. 최초 honor job은 apt Microsoft 저장소 403으로 Chromium 설치 실패, 재실행 honor job 153068130191 success. 최종 로그 game 153067283098 / individual 153067282393 / shop 153067283459 / honor 153068130191 확인. 명예 원본 7/승인 9 layer 10 viewport, 방앗간 9 viewport, V3 mock save, storage 12 case 통과. Fixture 자동 검수이며 현재 운영 로그인/기기 실증과 구별.
- 실제 서비스 파일/DB는 수정하지 않았으며 네트워크 오류 메시지 표시 시 실제 게임 UI 위치의 안정성은 별도 실기 검수 대상. 최초 9px 실패 원인 단정 금지.

## 다음 작업
1. 안전한 실제 회원 로그인 후 새로고침/세션 유지/로그인 화면 점멸, 방앗간 로딩 요청과 준비 표시, 착용 미리보기 및 명예의 나무를 순서대로 확인. 실제 관리자 로그인 상태 유지 별도.
2. 실제 iOS Safari / Android Chrome / PC, 잠금·앱 전환·네트워크 제한 시간 복귀 및 실제 대전 완주. 자동 Chromium viewport와 구별.
3. 명예 보상 실제 지급/회수, 일일·월간 작업 최초 실행, 소유자 첫 실제 신규 상품 V3 저장 검증은 담당 관리사무소와 조율. 전체 전환 확인 후에도 원본/이력/백업 삭제 금지.
