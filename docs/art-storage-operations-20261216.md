# 짹짹클럽 이미지 Storage 운영 검증 (2026-12-16 KST)

## Current production state (supersedes the earlier 1/36 handoff)

- All 36 existing item_art published rows are V3 references; 40 layer-file references, all 40 matching verified primary and private backup Storage objects including byte sizes. 36/36 pass stored-valid, backup-ready and V3 eligibility checks. No existing item IDs, revisions, art coordinates, inventory, catalog approvals or history changed in this task.
- Existing originals retained: the art_storage_sources view exposes 73 distinct source images (3,916,936 raw bytes). No deletion.
- Existing read/backup QA: invoked private art_v3_qa_enqueue('read'), request 59 returned HTTP 200, revision 2, two historical versions, primary/backup verification true.
- Production jjack-art-portal v8 omitted the already-committed owner-only V3 writer route. Deployed the exact main file from commit 20df14d0ce7584383d73bdd9c74318c7a124f7d6 as v9, preserving prior gateway JWT config (the handler authenticates user itself). Retrieved deployed source and verified equality. No other Edge Function modified.
- The existing V3 writer validates user/session, owner, revision, art and upload signature; private content-addressed Storage uploads and byte/hash readback, separate private backup and readback, then controlled draft save only. Database RPCs for admin/write/verify are inaccessible directly to anon/authenticated and executable by service_role only. Never expose service keys.
- Real workshop UI created a deliberately unlisted QA item: `qa_storage_upload_20261216` ("QA Storage upload test", hat, normal, approved=false). It is eligible for first V3 draft save. The browser session expired during file-chooser upload; DB confirms no draft/revision was saved. Do not publish or approve sale. Resume as authenticated owner; upload a small valid transparent PNG via normal workshop, click draft save, confirm V3 draft, private primary and backup byte/hash verifications and render. Retain QA item until explicit cleanup approval.

## Pending

- Authenticated end-to-end upload + draft save test and preview reload. Browser login is required; do not simulate owner identity or weaken auth.
- Member shop, owned items and wear views, desktop/mobile and target mobile browsers; cache/API request profiling. Current V3 read adapters hydrate legacy payload for compatibility, so DB compactness alone is not proof of network performance improvement.
- Do not repeat migration for existing 36 V3 items. Keep original sources and history until separate owner approval.
