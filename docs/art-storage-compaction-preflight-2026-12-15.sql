-- 2026-12-15: Storage-only DB compaction preflight, intentionally READ ONLY.
-- Run on existing dott project. Do not use this as an UPDATE migration.
-- Candidate "storage:<sha256>.<ext>" is an experimental representation, not a live API contract.
-- Verified source view uses original DB images; the reconstruction checks JSON preservation,
-- not a fresh download. The verified registry records previous Storage readback SHA-256 checks.
--
-- Production result 2026-12-15 23:57 KST (no writes):
-- 73 distinct files verified, 193 references, 0 missing.
-- current: 36 snapshots, 2563389 -> 6585 logical JSON bytes, 0 roundtrip/hash mismatches.
-- history: 135 snapshots, 9896495 -> 24897 logical JSON bytes, 0 roundtrip/hash mismatches.
-- Direct JSON hashes change for all 171 snapshots. Never compact before legacy hash
-- and validation compatibility is established.
--
-- Cutover gates:
-- 1. Preserve private, immutable Storage files and independently test backup/restore.
-- 2. Support references and legacy data URI reads in admin list/get/history_get/save/publish,
--    member, economy/limited sale, honor and game consumers before changing writes.
-- 3. honor_art_hash currently computes md5(published::text) and calls valid_art.
--    Preserve the exact legacy hash across representation changes; recompute on real edits.
--    Check honor_rule_save, honor_reconcile, entitlement_preview and economy portal.
-- 4. Upload, download and hash-verify each new image before committing a reference.
--    Test conflicts, publish, restore, missing objects, and authorization. Preserve all coordinates.
-- 5. Verify admin and member signed URL access, desktop/mobile/iPad and CI.
-- 6. Obtain explicit approval before removal of DB originals; verify production backup and
--    rollback, then separately assess physical PostgreSQL disk reclamation.
-- No changes to catalog, sales, awards, inventory, balances, artwork or game logic here.
with docs as (
 select 'current' as source,item_id,revision,'draft' as slot,draft as art from jjack_private.item_art
 union all select 'current',item_id,revision,'published',published from jjack_private.item_art
 union all select 'history',item_id,revision,'draft',draft from jjack_private.item_art_history
 union all select 'history',item_id,revision,'published',published from jjack_private.item_art_history
), verified as (
 select s.path,s.image from jjack_private.art_storage_sources s
 join jjack_private.art_storage_verified v on v.path=s.path and v.bytes=s.bytes
 join storage.objects o on o.bucket_id='jjack-art-private' and o.name=s.path and (o.metadata->>'size')::integer=s.bytes
), joined as (
 select d.*,f.path fp,b.path bp,f.image fi,b.image bi
 from docs d left join verified f on f.image=d.art#>>'{front,image}'
 left join verified b on b.image=d.art#>>'{back,image}'
 where d.art is not null
), front_only as (
 select *,case when fp is not null then jsonb_set(art,'{front,image}',to_jsonb('storage:'||fp),false) else art end as a1 from joined
), compact as (
 select *,case when bp is not null then jsonb_set(a1,'{back,image}',to_jsonb('storage:'||bp),false) else a1 end as candidate from front_only
), restore_front as (
 select *,case when fp is not null then jsonb_set(candidate,'{front,image}',to_jsonb(fi),false) else candidate end as r1 from compact
), restored as (
 select *,case when bp is not null then jsonb_set(r1,'{back,image}',to_jsonb(bi),false) else r1 end as roundtrip from restore_front
)
select source,count(*) as snapshots,
 count(*) filter(where (art#>>'{front,image}' is not null and fp is null) or (art#>>'{back,image}' is not null and bp is null)) as missing,
 count(*) filter(where roundtrip is distinct from art) as roundtrip_mismatch,
 count(*) filter(where md5(roundtrip::text) is distinct from md5(art::text)) as legacy_hash_mismatch,
 count(*) filter(where md5(candidate::text) is distinct from md5(art::text)) as direct_hash_changes,
 sum(octet_length(art::text)) as original_json_bytes,
 sum(octet_length(candidate::text)) as candidate_json_bytes
from restored group by source order by source;
