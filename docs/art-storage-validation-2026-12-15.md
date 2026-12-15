# Storage 이미지 V2 검수 (2026-12-15)

- 실제 서버 재확인: 디자인 36개, 기존 고유 이미지 73개, 검증/Storage 73개, 누락 0. cron 최근 2회 성공.
- 승인된 테스트 계정에 45초짜리 임시 세션을 발급하여 승인 상품 beanie 조회. jjack-art-portal storage:true 실제 HTTP 200 및 manifest 확인. 발급된 서명 URL로 첫 4바이트 범위 다운로드 HTTP 206 및 RIFF 확인. 무서명 public 경로 HTTP 400, 유효하지 않은 세션 HTTP 401 (manifest 없음). 실제 회원 세션/상품/재화 변경 없음. 관리자 JWT 전체 흐름 및 전체 signed download의 해시는 별도 검수 필요(기존 73개 authenticated readback 해시 완료).
- 연습 둥지 기존 모자/액세서리/의상/배경 조회에 공통 Storage loader 적용. 게임 보상·게임 로직 변경 없음. 기존 iframe에는 검증한 data URI 전달. 색상/눈/온라인 상대/명예 전용 별도 API는 기존 동작 유지.
- 잘못된 manifest에서 누락 필드를 null로 취급하지 않고 legacy API로 복귀. 실제 helper 추출 기반 Node 회귀 테스트 12개 및 기존 방앗간 CI 연결. 실제 사이트 DNS 접근 제한. PC/모바일 실기기 및 새 파일 업로드 자동 동기화 검증은 별도. DB 원본 보존, 삭제/축소 미실행.
