# 짹짹클럽 Storage 이미지 시스템 V1 (2026-12-15)

## 적용
- 비공개 버킷 jjack-art-private (PNG/WebP, 기존 이미지 제한 유지). 기존 item_art 및 item_art_history의 이미지 바이너리를 SHA-256 기반 불변 파일명으로 중복 제거하여 복제. 파일 재다운로드 후 원본 해시/길이 검증 성공한 경우만 registry에 기록. 초기 36 디자인 / 193 참조 / 73 고유 파일, 73 검증 성공, 0 실패. 기존 DB 행, 좌표, 상품 판매 및 보유 정책 변경/삭제 없음.
- jjack-art-storage-sync Edge Function 및 5분 주기 cron. DB 원본에 새 파일이 있으면 비공개 버킷에 복제. 실행별 2분 만료 난수 토큰 및 service-role 전용 RPC. Supabase 소유 net 스키마의 ACL 변경은 반영되지 않아 장기 토큰 사용을 폐기하고 자동 실행 요청에는 단기 토큰만 전달. 기존 Vault 값은 더 이상 사용하지 않음. 처리할 파일이 없으면 HTTP 요청 없음. Storage 메타데이터가 없는 파일도 다음 동기화 대상으로 탐지. 오류 시 원본으로 서비스 가능.
- jjack-art-portal v4: 권한 검증 후 opt-in storage:true 읽기만 90초 signed URL manifest 반환. 구형 클라이언트와 save/publish/sale 등 기존 동작 유지. 관리자 작업실 및 방앗간/회원 이미지 로더가 검증된 바이너리를 기존 data URI 형태로 복원하고 실패 시 기존 API 재호출. 서명 URL은 캐시에 저장하지 않음. 연습/온라인 게임 및 명예 화면의 별도 경로는 이번 전환 범위에서 제외.
- DB 원본은 의도적으로 보존: 즉시 복구 가능한 병행 전환. DB 용량 감소/완전 URL 전환은 별도 검증 후 결정. 원본 삭제 금지.

## 검수 및 복구
- 최초 복제 HTTP 200, 73개 원본 SHA-256 및 길이 검증, registry 및 Storage object 수 일치. 메인 JS 문법 검사 통과. 실제 서비스 PC/모바일, 인증된 회원/관리자 signed URL 왕복, 신규 업로드 UI 및 게임 화면 실기기 미검수.
- 이상 시 프론트의 fetchJjackArt opt-in을 중단하면 기존 응답으로 즉시 복귀. 기존 DB 원본과 수정 이력 유지. 자동 복제 일시 중단이 필요하면 관리자가 jjack-art-storage-sync cron을 비활성화. 다른 프로젝트 버킷에 영향 없음.
