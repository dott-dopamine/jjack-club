# 총괄 QA — 이미지 지연 로딩과 대기실/대전 연동, 2026-12-16 KST

## 범위
관리사무소의 최신 이미지 최적화(필요한 상품만 조회, 원격 참새 착용 이미지 지연 조회, 배치 codec 및 캐시 변경) 이후 독립 회귀 검수. 시작 main e38a227d253a6a7c1333bd6c0d1e074b99996262. 운영 데이터와 서비스 코드 변경 없음. 테스트 파일과 전용 workflow, 본 기록만 추가.

## 실제 배포 브라우저
- tests/remote-portrait-live-browser.cjs (3391ef84a8f4a69a5e0febcd03daeec5346e2adb), .github/workflows/remote-portrait-live-qa.yml (16e8bb15deda4d9aba7b992c947e2567d61f3bbe).
- GitHub Actions 49705500726, 3/3 job success: Firefox 153112992766, Chromium 153112993200, WebKit 153112993224. 각각 390×844 및 1440×900, 총 6개 실제 배포 페이지 로딩 성공. 모든 페이지의 다운로드 HTML SHA256 707de4b797e22ee565b3d1f733d49b2a434be7765d8dd5bd0b3d5976e67c363a, 각 checkout 원본 일치. 검수 종료 시 main의 index/관리 JS/배치 Edge Function/테스트 파일 동일 확인.
- 테스트용 API fixture의 가상 로그인만 사용했다. 실제 운영 페이지의 HTML/외부 서비스 리소스는 GET, 서버 API POST는 전부 fixture로 차단/대체. 회원 계정·대전·상품을 실제로 변경하거나 로그인한 것은 아님. 공개 저장소에 있던 아트 자료를 fixture로 사용(현재 운영 Storage의 바이너리 전부 다운로드한 검수 아님).
- 6회 모두 홈 숨은 카탈로그 art 요청 0, 5인 대기실에 필요한 6개 고유 ID만 요청(기본 멜빵 포함); 중복 착용한 이미지 중복 요청 0. 대기실 상대 앞뒤 레이어·배경·커스텀 깃털+기본 멜빵 마스크 확인. 목록 폴링 후 추가 art 요청 0. 상대와 CPU 착용 상태가 표시되는 5인 대전 진입 시 새로 필요한 1개 ID만 요청. 패 뽑기 조작 잠금 상태 정상.
- 각 브라우저 context offline 전환으로 navigator.onLine=false 및 게임 조작 차단 확인, online 복귀 후 테스트 서버 새 revision 재조회, list 외 실제 대전 조작 재전송 0, art 추가 요청 0. 별도의 가상 계정 B 로그인 및 서버 null 응답으로 이전 세션 art 캐시 재사용 차단 확인. 예기치 않은 API 호출·page error·실제 운영 mutation 0.
- 이 검사는 실제 브라우저 엔진을 이용하지만 실제 이용자 로그인/실제 iPhone Safari·Android Chrome/물리적인 네트워크 단절 및 실제 대전 완주를 대체하지 않는다.
- 관리사무소 최신 서비스 변경 ecd02ea8 관련 개별 Shop 49704977055, Game 49704976470, Honor 49704976435 모두 success 확인.

## 실제 운영 DB 보존(11:52 KST, 읽기 전용)
- 총 카탈로그 50, 전체 보유 23, 지갑 4,445, 원장 123, 전적 21, 공식 16. 기존 49개에 추가된 상품은 미승인 QA draft 1개(qa_storage_upload_20261216), 보유 증가 1개 및 잔액 증가 150은 승인된 신규 QA 계정 활동. 기존 기준 시각 이후 생성된 해당 테스트 계정을 제외해 대조.
- 기존 카탈로그 49 / MD5 d813388899213b95760db2ac457c8fb1, 기존 보유 22 / MD5 25958540a0a7ad3e928db1843a1ee2b5 모두 전환 전 기준과 정확히 일치. 기존 지갑 4,295, 원장 121, 디자인 history 122 역시 동일.
- 현재 공개 36/36 V3 유효, 동일 revision 원본 history legacy_hash 불일치 0, 공개 디자인 JSON 13,633바이트. 전체 이력 123(신규 QA draft 1). 현재 공개 이미지에 참조된 고유 파일 40개, 원본·백업 verified 및 실제 storage.objects 메타데이터 크기 불일치·누락 0. 원본/private 백업 각각 75개 verified / 75 objects, 전체 verified 메타데이터 불일치 0. 별도 export archive 2, 세 bucket 모두 public=false. 이는 실제 객체 메타데이터/이전 해시 검증 기록 대조이며 전체 파일 재다운로드 해시 검사 아님.
- 지갑/원장 불일치, 중복 원장, 고아 보유, 활성 명예 이미지 승인 hash 불일치, 활성 명예 권리 유효성 오류, 최근 1h cron 실패 모두 0. 명예 활성 규칙 12, 임시 착용권 9, 예약 작업 연속 실패 0. 실제 승인 회원 5명 × 특별 업적 5종=25 비교, 자격/보유 불일치 0.
- 실제 배치 Edge Function jjack-art-member-batch v4 ACTIVE의 index.ts 10,462자, GitHub main과 정확히 동일. 이미지 member read/exact/batch 및 V3 pack/unpack codec 관련 7개 RPC anon/authenticated 실행권한 0, service_role 실행권한 정상 확인. 사용자 세션 자체 권한은 기존 운영 실계정 QA 기록과 별개.
- 기존 디자인, 상품, 경제, 게임 정책, 계정, DB 수정·삭제 없음. 다른 채팅방의 작업과 충돌하지 않도록 신규 테스트/문서 경로만 사용.

## 남은 검수
실물 기기·물리 네트워크·실제 회원 완주, 자연 명예 예약 작업 최초 지급/회수 및 월간 마감, 관리사무소에 맡긴 실제 owner 신상품 저장/승인과 통제된 실서버 속도 비교. 기존 검사와 중복하지 않는다.
