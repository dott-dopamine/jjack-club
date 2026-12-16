# 브라우저 엔진 및 연결 복구 검수 — 2026-12-16 KST

## 실행 근거

- 시작 main `882171f4d6b1eefcb2dc40c254be929247113c1d` 확인 (직전 관리자 QA 기록과 동일).
- 새로운 독립 workflow `.github/workflows/browser-compatibility.yml`, commit `a151f577aab170f7bf954f21a50cb03092c53e43`.
- [실행 49695492265](https://github.com/dott-dopamine/jjack-club/actions/runs/49695492265): completed/success, Chromium 153079574051 / Firefox 153079573759 / WebKit 153079573527 모두 success. 각 job 로그의 viewport별 완료 기록 확인.
- 기존 서비스/DB/브라우저 테스트 원본을 변경하지 않음. 실제 운영 사이트 공개 화면에서 읽기용 상태 API만 허용하고 로그인/가입을 제출하지 않음. 원본 테스트는 실행 서버 내 임시 복사본에서 엔진을 바꾸고 네트워크 오프라인/온라인 트리거를 브라우저 컨텍스트 제어로 변경해 사용함.

## 결과

| 검사 | Chromium | Firefox | WebKit |
|---|---:|---:|---:|
| 운영 HTTPS 공개 화면 및 상태 API (PC/모바일 프로필) | 2/2 | 2/2 | 2/2 |
| 격리 게임/5인 CPU 혼합 및 브라우저 네트워크 끊김·복구 | 12/12 | 12/12 | 12/12 |
| 격리 명예의 나무 | 기존 성공, 이번 미실행 | 10/10 | 10/10 |
| 격리 방앗간 착용 미리보기 | 기존 성공, 이번 미실행 | 9/9 | 9/9 |

총 80개 엔진-검사-화면 조합 통과: 실제 공개 화면 6개, 격리 게임 36개, 명예 20개, 방앗간 18개. 모바일 프로필은 Chromium Pixel 7, WebKit iPhone 13, Firefox 390×844 터치 viewport. 3개 엔진의 실제 공개 상태 API 응답 open=true, 한글 필드 입력값 보존(자동 fill, 실물 IME 입력법 검증 아님), 관리자/회원 로그인 탭 전환, 화면 가로 넘침 없음(로그인 카드 범위), 참새 이미지, pageerror 없음 확인.

게임 테스트에서는 기존 synthetic offline/online event dispatch 대신 Playwright context.setOffline(true/false)와 navigator.onLine 상태 검사를 사용. 12개 규격에서 실제 브라우저 네트워크 에뮬레이션의 offline 상태 및 조작 차단, 요청 전송 차단, 최신 서버 역할 fixture snapshot 조회, stale revision 거부, 재전송/차감 없음 검증. 운영 회원이나 운영 게임 서버를 사용하지 않았고 실제 통신망을 끊은 것은 아님. 명예 및 방앗간은 기존 fixture/mock test를 다른 엔진에서 실행. 운영 데이터 및 상품 변경 없음.

## 미완료 및 실물 기기 검수

자동 WebKit은 iPhone Safari 앱 또는 iOS 실물과 다르며, Chromium Pixel 프로필은 Android 실물과 다르다. Firefox viewport도 사용자 실제 모바일 브라우저가 아님. 실물에서 다음 항목을 확인해야 한다.

- iPhone Safari, Android Chrome, 실제 PC 브라우저: 기기/OS/브라우저 버전, 로그인·새로고침, 방앗간·명예의 나무 표시, 한글 IME 입력 및 세로/가로 스크롤 확인.
- 화면 잠금 및 앱 전환 후 짧은 시간 내 복귀, Wi-Fi/모바일 데이터 전환 및 실제 통신망 끊김. 온라인 게임의 제한 시간/자발적 이탈 정책을 유지하고, 실회원의 고의 패널티/취소가 발생하지 않게 합의한 테스트 환경에서 진행.
- 실제 5인 회원 및 2회원+3CPU 자연 완주와 최종 정산 검수. 통제된 DB 엔진 25국/롤백 검사와 구별.
- 명예 보상 실제 지급·회수 및 최초 예약 작업은 별도로 추적한다. 기존 회원 및 관리자 운영 화면 QA 기록 참조.
