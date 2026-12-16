# Existing product V3 migration — batch 1, 2026-12-16 KST

- Scope: owner previously approved five ordinary items; beanie, brooch, cloud, cozy_window, explorer_vest. No other design, catalog, sale approval, inventory, or history updates were made.
- Full portable restore drill request 55: HTTP 200, 74 files, 36 current designs, 122 history rows, 171 refs, exact current-manifest match true. Existing primary and backup objects verified; the current-only conversion required no new binary uploads.
- Guarded transaction preserved exact legacy JSON reconstruction, revision and timestamps, original history rows, catalog and inventory snapshots, and owner edit eligibility. First attempt rolled back on ambiguous SQL catalog alias; corrected alias and second transaction succeeded. Published art only changed to V3 references. History remains raw for rollback.
- Post-query confirmed 6/36 current designs compact, 122 history rows unchanged, all 5 new references stored-valid and backup-ready. Current five published JSON documents went from 302118 to 1683 bytes (logical JSON only; no physical DB savings claimed).
- Actual member-facing PC/mobile visual verification and real owner-authenticated newly created item V3 save remain pending. No original data deleted, no bulk compaction or space reclamation performed.
- Existing authenticated writer jjack-art-write-v3 v4 supports new eligible items and already compact items with verified primary/backup readbacks. No new API or authorization bypass introduced.
- Rollback: lock each item; only if version=3, revision unchanged, draft null and legacy_hash matches corresponding raw history row, restore published from that same history revision. Preserve metadata and do not overwrite later edits.
