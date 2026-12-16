# 짹짹클럽 이미지 Storage 운영 검증 (2026-12-16 KST)

## Current production state (supersedes the earlier 1/36 handoff)

- All 36 existing item_art published rows are V3 references; 40 layer-file references, all 40 matching verified primary and private backup Storage objects including byte sizes. 36/36 pass stored-valid, backup-ready and V3 eligibility checks. No existing item IDs, revisions, art coordinates, inventory, catalog approvals or history changed in this task.
- All 36 current published references match the same-revision history record (either identical V3 or exact pack of the original legacy JSON); all 36 have no pending draft.
- Actual owner workshop previews for beanie (revision 1), brooch (3), cloud (3), cozy_window (4), explorer_vest (2) loaded successfully: visible data images or scene backgrounds rendered after selecting each item. No edit/save on existing products.
- Existing originals retained: the art_storage_sources view exposes 73 distinct source images (3,916,936 raw bytes). No deletion.
- Existing read/backup QA: invoked private art_v3_qa_enqueue('read'), request 59 returned HTTP 200, revision 2, two historical versions, primary/backup verification true.
- Production jjack-art-portal v8 omitted the already-committed owner-only V3 writer route. Deployed the exact main file from commit 20df14d0ce7584383d73bdd9c74318c7a124f7d6 as v9, preserving prior gateway JWT config (the handler authenticates user itself). Retrieved deployed source and verified equality. No other Edge Function modified.
- The existing V3 writer validates user/session, owner, revision, art and upload signature; private content-addressed Storage uploads and byte/hash readback, separate private backup and readback, then controlled draft save only. Database RPCs for admin/write/verify are inaccessible directly to anon/authenticated and executable by service_role only. Never expose service keys.
- Real workshop UI created a deliberately unlisted QA item: `qa_storage_upload_20261216` ("QA Storage upload test", hat, normal, approved=false). It is eligible for first V3 draft save. After re-authentication, uploaded a synthetic transparent PNG using the normal workshop file chooser and clicked the ordinary '임시 저장' button. Completion confirmed in UI; refreshed list and confirmed persisted front layer visibly rendered on the sparrow preview. DB: revision 1, V3 draft, 372 JSON characters; content-addressed WebP 1,240 bytes; primary and backup verified, one matching save-history row, published=NULL, approved=false. Do not publish or approve sale. Retain QA item until explicit cleanup approval.

## Pending

- Authenticated end-to-end upload + draft save and preview reload: PASSED. No further sign-in needed for this verification.
- Member shop, owned items and wear views, desktop/mobile and target mobile browsers; cache/API request profiling. Current V3 read adapters hydrate legacy payload for compatibility, so DB compactness alone is not proof of network performance improvement. The member UI has in-flight request deduplication, a batch endpoint (max 8 items), and scoped IndexedDB TTL 10 minutes. The opt-in single-item portal currently hydrates V3 and then signs storage URL(s), which can cause redundant Storage downloads; profile/test any change before deploying it.
- Do not repeat migration for existing 36 V3 items. Keep original sources and history until separate owner approval.
