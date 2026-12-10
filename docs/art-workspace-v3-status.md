# 관리사무소 작업실 V3 (2026-12-10)
## 적용
- 실제 공통 bird() viewBox -5 -38 166 194 기준 표준 도안 PNG 664×776 내보내기. 기본 원본(plain-plain-normal) 별도 다운로드. 표준 도안과 동일 비율 이미지 자동 좌표 [-5,-38,166,194], 자동/표준/자유 선택. 표준 이미지 최대 776px, 자유 이미지 기존 최대 512px, 기존 서버 파츠 용량 제한 유지. 투명 배경 위 상품만 제작해야 하며 기본 참새를 상품 이미지에 함께 저장하지 말 것.
- 기존 편집기 디자인과 배경 4:5 처리 유지. 모서리 비율 잠금 기본 체크, 카테고리별 근사 가이드(모자/목/안경/몸통), 중심선 및 수평 기준선, 가로 중앙 정렬, 저장 위치/표준 위치 초기화. PC/모바일 크기 착용 미리보기는 동일 bird 렌더러와 portrait CSS 사용. PNG 내보내기는 Canvas로 기본 참새와 실제 활성 파츠를 레이어 순서대로 합성. 비등록 기존 CSS 그라디언트 배경은 기본 그라디언트로 내보내며 실제 화면과 픽셀 일치 보장하지 않음.
- 미리보기 체크와 저장되는 사용 여부를 분리. front/back 별도 enabled, 삭제 시 null 및 removed 표시 보존, 재업로드 가능. 이전 상품은 enabled 생략 시 사용 중. 최소 1개 활성 파츠 필요. 배경은 활성 front만 허용. 공통 렌더러 및 연습 iframe 렌더러에서 disabled 제외. 기존 데이터 변경 없음.
- revision history는 기존 17개 item_art의 현재 revision부터 스냅샷 보존. save/publish 때 스냅샷 추가. 관리자 전용 최근 50개 버전 목록, 적용본/편집본 비교 및 편집본 복원 후 임시 저장→디자인 승인 필요. 과거 버전은 이전 스냅샷이 존재하지 않아 소급 복원 불가. 판매 정책 및 판매 상태 유지.
## 반영 및 확인
- DB 마이그레이션 docs/art-workspace-v3.sql 적용. jjack-art-portal v3 ACTIVE, API 소스 supabase/functions/jjack-art-portal/index.ts. main UI 커밋 1d23a845bf0deba8ffa7b08d9c9f3b78f9528e8c, 02bc84a1e3f02d8ee2da415c2ba2d3d7d340a3f5, eb43ff02d4617745836e0947065f7230e27d9cae.
- 기존 item_art 17개, 현재 revision 이력 17개, 정확한 draft/published 스냅샷 17개, 유효성 검사 실패 0개. 익명 및 일반 인증 역할의 이력 테이블 SELECT 권한 없음. 테스트 상품을 트랜잭션으로 생성하여 뒤 파츠 삭제 후 save/get/publish/sale, history 조회 및 이전 디자인 복원, 판매 상태 및 적용본 보존, 앞 파츠 비활성화/뒤 파츠 단독 및 전부 비활성 거부 검증 후 롤백. 테스트 상품 잔존 0.
- 전체 main JS와 연습 iframe JS 구문 검사 통과. 공통 safeArt/drawArtLayer의 앞/뒤 단독 및 비활성 제외 단위 검사 통과.
- 실제 배포 사이트 접속은 DNS 제한으로 실패. GitHub push workflow 결과 없음. 실제 PC/모바일 브라우저, iOS Safari/Android Chrome, 파일 다운로드, 터치 편집, 실제 회원 착용 및 랜덤 판매 실기기 검수 미완료. 판매 승인 및 데이터 유지 검증은 서버 RPC 기반이며 실제 판매는 수행하지 않음.
