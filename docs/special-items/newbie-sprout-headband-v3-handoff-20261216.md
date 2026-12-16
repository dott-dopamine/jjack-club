# 새내기 새싹 머리띠 — V3 저장 및 총괄방 인수인계 (2026-12-16 KST)

## 승인 및 완료 상태
- 제이 디자인 시안 승인. 상품명 새내기 새싹 머리띠, 모자(hat), 특별 업적, 비판매, 온라인 대전 5회 정상 완료로 확정.
- 실 운영 대표 관리자 작업실에서 기존 `newbie_sparrow_badge`의 앞쪽 파츠만 교체하여 임시 저장. 기존 ID 재사용 권장 (중복 보상·명예 제외 ID 연계 유지), 새 상품 추가·기존 DB 데이터 삭제 없음.
- UI에서 V3 임시 저장 완료, 이중 백업 확인, 판매 상태 유지 안내. 목록 새로고침 후 저장 파츠 렌더링 및 좌표 [31,3,94,57.88] 일치 확인. PC/모바일 프로필 축소 미리보기 확인; 실제 iOS/Android 실기기 미검수.
- 실제 DOM에 재로딩된 WebP 추출 후 SHA256 일치 확인: 2dd91057c12db9f6956a5a778d35d7690564957360111febbe936c7267e2324a, 22,738 bytes, 512×315 RGBA (1153×710 고해상도 원본으로 작업; 작업실 자동 변환). 원본/백업 Storage object matching 1/1, matching history 1/1, draft legacy_valid=true, revision=3. 뒤 파츠 null, placement=free. 재현용 정확한 서버 파츠와 좌표: `newbie-sprout-headband-v3-revision3.json` (commit 979a4c11bc5a94378c2cd5158e803157bfa1d76b). 원본 디자인 파일은 Library libfile_0e07a06cf1408191a18acfbffac9c820.
- 기존 공개 배지 원본 V3는 그대로 (front position [84,97,22,22.28], dbf3f3c72df7e6b68dc5827fc95544093f29b1b39d2efef582b3e76a182fa867.webp). 카탈로그 name=새내기 참새 배지, slot=acc, rarity=특별, price=0, approved=false, 보유 0명/착용 0명 확인. 의상방에서는 신규 draft를 공개하지 않았고 지급 조건이나 기존 카탈로그를 변경하지 않았음.

## 총괄방 연계 요청 (이 문서 시점 미실행)
1. 최신 코드/DB 상태 재확인: `special_achievement_status`의 기존 신규 보상 레코드만 10→5 (표시 문구, target, least); 정상 온라인 집계 함수 `special_online_count`는 유지. 연습·취소·CPU 전용 연습 제외 정책 유지, 기존 정상 CPU 혼합 온라인 포함 정책을 임의 변경하지 않음.
2. 기존 item_id `newbie_sparrow_badge` 보존을 권장. 같은 트랜잭션에서 카탈로그 name=새내기 새싹 머리띠, slot=hat, 지정된 검증된 V3 draft를 실제 적용본으로 공개(기존 이력/원본 보존, 기존 승인 및 V3 publish 로직 사용)하도록 조율. 새 머리띠와 이전 배지의 잘못된 조합/이중 지급 방지. 현재 `special_publish_grant`는 old.published IS NULL 조건이므로 기존 공개 상품 수정 시 자동 소급 지급이 그 트리거만으로 보장되지 않음.
3. 5회 조건 전환 후 기존 정상 달성자 소급 검증 및 중복 방지. 현재 approved non-test 계정 후보 5명 중 온라인 완료 5회 이상 2명, 10회 이상 0명 (도트 유효 회원/상태 추가 검증 필요). 기존 일반 10회 도감 미션·씨앗·다른 업적은 변경 금지.
4. 기존 frontend `publishedOnlyArt`가 이 ID를 포함하며 서버 카탈로그에 따라 이름/slot/조건을 표시; 현재 index.html에서 해당 ID 이외 하드코딩 이름 발견하지 않음. 실제 공개 전 방앗간 표시, 4/5회 경계, 미보유 착용 거부, 중복 지급, 모자 슬롯 상호 배타, 다른 액세서리 동시 착용, 판매 불가 및 현재 원장/다른 아이템 보존 검수.
5. 삭제된 일반 sprout 머리핀은 재등록 금지. 사용자 요청에 따라 기존 상품 삭제 후 지갑·구매 원장 불변 확인 기록은 `newbie-sprout-headband-retirement-20261216.md` 참고.

## 최신 추가 반영 — 제이 직접 디자인 승인 후 (2026-12-16 KST)
- 제이가 실제 작업실에서 V3 디자인 승인 완료. 운영 재조회 revision 4, draft=NULL, published V3 valid=true, 이미지 hash/좌표 그대로, 동일 publish history 1건 확인.
- 사용자 요청에 따라 기존 ID `newbie_sparrow_badge`의 카탈로그 상품명 **새내기 새싹 머리띠**, 슬롯 **hat(모자)** 로 변경 완료. 기존 승인 디자인, 상품 ID, 특별 등급, price=0, approved=false(비판매) 유지. 타 상품 48행, 보유 22행, 지갑 10행, 원장 123행의 전후 해시 일치. 기존 배지 원본/이력 삭제 없음. 보유 및 착용 0명 확인 후 변경. 별도 소스 배포 없음; 작업실과 방앗간은 서버 카탈로그 기준.
- 위 이전 인수인계 중 상품명/분류/디자인 공개 작업은 이제 완료로 대체된다. **총괄방 잔여: special_achievement_status 10→5, 소급 지급 및 경계·중복·착용 검수.** 해당 함수는 이 시점에 기존 10회 유지 확인; 이 방은 지급 로직을 변경하지 않음.
