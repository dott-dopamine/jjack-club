# 짹짹클럽 백업·장애 복구 운영 가이드

작성: 2026-12-14 18:26 KST 기준. 백업 **점검 문서**이며 실제 DB 덤프 또는 복구 완료 기록이 아니다.

## 운영 상태와 확인 범위
- 기존 dott Supabase 프로젝트 ACTIVE_HEALTHY, 조직 Free 플랜. 55개 DB 마이그레이션 이력 확인(최근 jjack_mission_online_completion).
- GitHub Pages 34f92a3e6fb75f7c329f352e58318ef3c114cb30 빌드/배포 성공(49253943681). 배포 Edge Function 9종 소스 동기화는 직전 검수 통과.
- 현재 계정 9, 지갑 9, 원장 44, 보유 6, 상품 38, 상품 이미지 25, 디자인 이력 71, 미션 수령 14, 게임 결과 9. 지갑-원장 불일치 및 현재 디자인 스냅샷 누락 0.
- Free 플랜에서 자동 백업을 보장하지 않으므로 별도 논리 백업 필요. 연결된 도구에서 실제 백업 목록, 보존 기간, PITR 활성화 여부, 다운로드 및 격리 복원은 확인/실행 불가. 사용자 승인 없는 유료 전환·신규 프로젝트·운영 복구 금지.
- DB 백업과 코드 이력은 별개. 실제 회원 정보나 비밀번호 해시, 세션, 장부, API 비밀값은 GitHub/채팅에 저장하지 않는다.

## 권장 백업 운영안 (아직 스케줄 설정되지 않음)
- 정식 출시 전 최초 전체 논리 백업을 운영자만 접근 가능한 암호화 저장소에 보관. 이후 매일 1회 및 주요 DB 변경 직전 권장(시간과 보존 기간은 운영자 협의).
- 공유 dott 프로젝트이므로 짹짹클럽 스키마뿐 아니라 기존 도파민 회원/관리자 인증과 연결된 데이터 및 함수 의존성을 확인해야 한다. 일부 테이블만 복사한 것을 전체 복구 가능한 백업으로 간주하지 않는다.
- 공식 CLI 가이드에 따라 로컬에서 roles.sql, schema.sql, data.sql 및 필요한 migration history 백업. 인증 정보는 로컬 비밀 관리 수단으로 제공하고 백업 파일은 저장소 외부에 보관. 백업 성공·파일 존재·해시·시각·암호화 상태 기록, 다른 안전한 저장 위치에 복제. Storage 사용 파일은 DB와 별도 보존, Edge 소스 및 배포 설정/필수 환경변수 이름 목록 보존(비밀 값은 승인된 비밀 저장소).
- 실제 복구 가능성은 승인된 격리 환경에서 복원 시험 후 판단. 신규 유료 프로젝트나 운영 복원은 별도 승인. 공유 서버의 스케줄러·외부 호출이 격리 환경에서 중복 실행되지 않도록 복원 전 검토.

## 장애 대응 순서
1. 장애 시각, 사용자 증상, 최근 배포/마이그레이션, 원인 및 영향 범위를 기록. 데이터 손상 의심 시 사용자 승인 하에 추가 변경을 제한하고 현 상태를 먼저 안전하게 보존.
2. 화면 코드 장애라면 DB 변경 없이 호환성이 확인된 이전 GitHub 버전을 검토. API 장애는 검증한 운영 소스 및 JWT 설정과 DB 호환성을 확인. 무조건 이전 코드로 덮어쓰지 않는다.
3. 데이터 손상 시 복구 지점과 손실 예상 범위 검토. 공유 dott DB를 과거로 되돌리면 다른 서비스와 이후 거래도 손실될 수 있으므로 운영 전체 복원을 자동 실행하지 않는다.
4. 격리 복원 후 회원-지갑-원장, 보유-착용, 상품-디자인 버전, 미션-보상, 경기-정산, 관리자 권한, 입고 및 타임아웃 예약 작업을 대조. 백업 이후 거래의 재반영은 중복 지급 방지 및 사용자 승인 하에 수행.
5. 검수 후 운영 재개 판단 및 실제 PC/iOS Safari/Android Chrome 접속 확인. 운영자에게 원인, 복구 지점, 데이터 손실 여부를 보고.

## 다음 확인
- Supabase Dashboard > dott > Database > Backups 화면에서 실제 백업 가능 여부 확인.
- 공식 백업 문서: https://supabase.com/docs/guides/platform/backups
- CLI 백업/복원: https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore
- 백업 파일 생성·암호화 보관·격리 복원은 아직 미완료. 기존 4라운드 실전 및 최초 한정판 입고 대기는 변경 없음.
- 이번 점검에서는 운영 DB, 회원 자산, PC/모바일 화면 및 서버 설정 변경 없음.

## 2026-12-14 무료 백업 실행 도구 준비
- 공개 GitHub 저장소에는 백업 파일/DB 접속 URL/비밀 키를 저장하지 않는다. GitHub Actions의 공개 저장소 자동 덤프 커밋 방식은 사용하지 않는다.
- `scripts/backup-dott-db.py` 로컬 실행 도구: dott Session pooler URL을 숨김 입력 또는 로컬 비밀 관리 도구가 제공하는 JJACK_BACKUP_DB_URL 환경변수로 받는다. roles/schema/data 및 migration history 덤프를 별도 암호화 디스크의 임시 작업 폴더에 생성, GPG 공개키로 암호화, 완성된 암호문 및 SHA-256만 남긴다. Git 저장소 경로를 거부하고 CLI 로그를 공개하지 않는다. 평문 임시 파일은 정상 종료 시 삭제하나 강제 종료 시 잔류할 수 있으므로 암호화 디스크 필수.
- 최초 PC 설정: Python 3.11+, Supabase CLI 및 Docker(공식 가이드), GPG 설치. 운영자만 가진 GPG 키 생성 및 개인키 안전 보관. Supabase dott Connect > Session pooler에서 URL 확인, DB 비밀번호는 숨김 입력으로 제공(채팅 금지). 실제 사용 CLI의 `supabase db dump --help`에서 --remote 및 --yes 지원 확인. 실행: `python scripts/backup-dott-db.py --output "개인 암호화 백업 폴더" --recipient "GPG 공개키 지문"`.
- 최초 실 DB 덤프/복호화/격리 복구 성공 확인 이후에만 PC 스케줄러와 OS 비밀 저장소를 연결한다. 자동화 예정 주기 매일 1회, 보존 기간은 추후 승인. 현재 스케줄 미설정. Storage 객체 자체와 Edge Function 설정/비밀은 별도 백업 대상. 운영 복구 및 신규 프로젝트는 하지 않음.
- 참고: https://supabase.com/docs/guides/platform/backups 및 https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore (현재 공식 문서).
