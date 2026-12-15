# Real owner V3 workshop pilot — 2026-12-16 KST

- User reported clicking the workshop pilot. Live logs: 00:43:16–18 KST, preflight, test_ready, register and test_save RPCs HTTP 200, final jjack-art-write-v3 HTTP 200. No 503 on this request.
- Verified registry count rose from 73 to 74. Existing design rows 36 and history rows 122 unchanged. Mushroom art/history rows both zero and sale approval false after request. This is consistent with successful rollback-only pilot.
- The user did not supply credentials; normal authenticated workshop was used. No original images deleted. The newly verified test file remains in private Storage.
- Next gates: independent backup and restore of compact-only files, persistent compact-row QA and PC/mobile validation, before default compact writes. Historical 503 root cause remains unconfirmed despite successful isolation and pilot.
