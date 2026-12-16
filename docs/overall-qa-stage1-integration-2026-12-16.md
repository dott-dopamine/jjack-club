# 짹짹클럽 총괄 종합 검수 1차 — 2026-12-16 KST

## 최종 판정
**1차 운영 배포·DB·인수인계 교차 확인 통과 / 2차 전용 QA 계정 실사용·동시 요청 및 실기기 검수 대기.** 필수 자동 검수가 끝난 게임·관리사무소·UI/UX방의 기존 테스트를 임의 재실행하거나 main에 병합하지 않았다. 이번 SQL 검사는 읽기 전용 조회만 수행했으며 운영 데이터·권한·정책·서비스 코드·Storage 변경 없음.

## 기준 및 교차 확인
- 기준 main `166ec05898b5010f75aa20f26f1259db6fed880a`, [Pages 배포 성공](https://github.com/dott-dopamine/jjack-club/actions/runs/49719120948). 마지막 서비스 코드 변경 b67ce282177bfa7fb3aac53bc6784cfc0deffdec의 [공유 게임](https://github.com/dott-dopamine/jjack-club/actions/runs/49718910776), [방앗간](https://github.com/dott-dopamine/jjack-club/actions/runs/49718910710), [명예](https://github.com/dott-dopamine/jjack-club/actions/runs/49718910680) workflow success. 실제 Chrome 회원 진입 화면 새 소개 문구, 입력 및 로그인 활성, 정상 상태 안내 미노출 확인. 이 차수는 실제 인증 제출 없음.
- Supabase dott ACTIVE_HEALTHY/PostgreSQL 17.6. jjack Edge 함수 18/18 ACTIVE 및 각각 운영 index.ts와 위 main GitHub 파일 일치(줄끝 공백 정규화). 회원·대전 개방, series·CPU 활성, CPU 보상률 50% 유지.
- UI/UX QA 브랜치 `qa/uiux-art-second-pass-20261216` 테스트, workflow, 결과 및 인수인계 문서 4개 존재·main에는 0개. [QA run 49707641536](https://github.com/dott-dopamine/jjack-club/actions/runs/49707641536) success. 게임/관리사무소 최종 인수인계 문서 확인. 별도 브랜치 미병합.

## 현재 운영 정합성 (개인 식별자 미기록)
| 항목 | 읽기 전용 확인 |
|---|---|
| 계정/지갑 | 10/10 (테스트 계정 4), 지갑 합계 4,445씨앗, 원장 123행 |
| 재화 | 지갑-원장 불일치/음수 잔액/중복 event_key 모두 0 |
| 대전 | 총 18건, 미종료 0, 열린 방 0, 전적 21/공식 16, 중복 전적 0 |
| 카탈로그/보유 | 49종/24건, 고아 보유 0, 잘못된 착용 슬롯·소유 권리 0 |
| 정상 승인 회원 | 지갑·외형 누락 0, 자격 없는 활성 세션 0 |
| 새싹 머리띠 | 특별·hat·0씨앗·판매 제외·revision 4, 조건 5, 보유 2, 자격 미지급 0, 5회 미만 보유 0 |
| 디자인/백업 | 공개 36/36 V3 stored-valid 및 backup-ready, 이력 누락 0, 현재 이력 125, 초안 1 유지 |
| Storage | primary/backup 각각 76개, 이름·크기 메타데이터 불일치 0, 검증 등록 각 76개, jjack 3개 bucket private; 원본 바이트 재다운로드는 하지 않음 |
| 권한 | private table 49/49 RLS 활성, private 관계 객체 anon/authenticated 직접 권한 0, private/public jjack 함수 147개 직접 EXECUTE 0, schema USAGE 없음 |
| 명예 | 활성 규칙 12, 승인 이미지 해시 불일치 0, 착용권 8, 비자격 보유 0, 실제 지급 기록 9/회수 1, 유지 예상 8, 추가 지급·회수 예상 0 |
| 예약 작업 | jjack 관련 7개 활성, 최근 24시간 조회 시 실패 0; 명예 마지막 성공 13:26 KST, 연속 실패 0; 월간 기록 0 (첫 월 마감 미도래) |

관리사무소 인수인계 catalog 50/보유 23 → 현재 49/24의 차이는 [사용자 승인한 기존 sprout 머리핀 삭제](special-items/newbie-sprout-headband-retirement-20261216.md) catalog -1/보유 -1(착용 해제, 원장/지갑 보존), [새내기 머리띠 2명 소급 지급](overall-qa-newbie-sprout-headband-2026-12-16.md) +2로 대조 일치. 삭제 상품의 catalog/보유/착용 잔존 0. 명예 회수 기록 1건은 영구 보유 아님, 실제 착용 해제 false; 강제 탈착 실증으로 과장하지 않는다.

## 공유 DOTT 보안 권고
Advisor INFO RLS no policy 51건은 private 직접 권한 차단과 별개. WARN search_path 1, anon executable security definer 9, authenticated executable 12, Auth password protection 1은 기존 공유 DOTT 프로젝트 범위(중복 포함)로 재확인, 짹짹클럽 함수 관련 해당 WARN 없음. 프로젝트 전체 무경고/독립 침투 테스트 완료 아님. 공유 기능 영향이 있으므로 별도 승인·검토 없이 설정이나 권한 변경하지 않음. [Supabase 지침](https://supabase.com/docs/guides/database/database-linter?lint=0028_anon_security_definer_function_executable), [Auth 보호](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection).

## 남은 통합 체크리스트
- [ ] 2차: 기존 **전용 QA 계정** 로그인 가능 세션 확보(현재 회원 브라우저는 로그인 화면). 기존 보유/착용/잔액 기준값 조회 후 광장·방앗간 상시/특별(새싹 머리띠 5회 조건·진행률·모자/액세서리 미리보기)·옷장·나의 둥지·명예의 나무·도감 방문, 미리보기 원복, 새로고침 및 로그아웃/재로그인, 기준값 동일 확인. 실제 일반 회원 정보나 코디를 임의 수정하지 않음.
- [ ] 2차: 전용 QA 계정의 실제 Edge HTTP 권한 검수. 별개 비대표 Auth와 회원 세션으로 관리자 요청 차단, 타인 정보/인벤토리 접근 거절. 116/116 기존 DB 테스트를 실제 HTTP 결과로 대체하지 않음.
- [ ] 3차: 서로 독립된 QA 세션의 동시 구매·한정판 재고 마지막 1개·동일 요청 중복 지급/씨앗 조정 충돌. 실제 상품/재화 및 정상 회원 불변식, 격리 또는 명시적으로 승인된 QA 범위에서만 실행.
- [ ] 3차: 2~5인 실제 다회전·특히 5인 4바퀴 20국 및 2회원+3CPU 완주, 대전 중 이탈 경고·재접속·정산/공식랭킹·도감 연동. 실제 고의 패널티/장기 통신망 단절은 격리 QA에서만. 기존 82국/3엔진 결과를 중복 단순 반복하지 않음.
- [ ] 4차: PC 실제 사용, iOS Safari·Android Chrome·iPadOS Safari, 320~430px 주요 규격 및 물리 화면 회전, 한글 IME, 키보드/주소창/안전 영역, 실제 잠금·앱 전환·Wi-Fi/모바일 전환·짧은 단절 복귀, UIUX 기존 13항목. 실물 미확보 시 미검수 유지.
- [ ] 4차: 새내기 머리띠 실제 회원용 렌더 및 시각적 겹침 점검, 명예 권리의 실제 회원 옷장 및 자연 변동 시 착용 해제, 최초 월간 마감(2027-01-01 00:05 KST 이후) 확인. 운영 이미지 손상 주입 및 기존 원본 삭제 금지.
- [ ] 5차: 발견된 결함만 수정·관련 회귀 검사·정식 오픈 승인. 결함 없는 기능 재설계 금지.

관련 기록: [게임](game-qa-final-handoff-2026-12-16.md), [관리사무소](management-office-final-handoff-2026-12-16.md), [UI/UX](https://github.com/dott-dopamine/jjack-club/blob/qa/uiux-art-second-pass-20261216/docs/uiux-final-handoff-2026-12-16.md), [로그인](login-entry-2026-12-16.md), [명예 활성화](overall-qa-honor-activation-2026-12-16.md).

1차 결과와 2~5차 체크리스트 기록. 기존 자동 검수 통과와 실제 물리 장치/다중 계정 실사용 완료는 구별한다.
