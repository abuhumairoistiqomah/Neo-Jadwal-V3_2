# E-Jadwal V3.20 RC1.7.1 HF10.2 — Integration hotfix

## Basis and merge
- Base: uploaded HF10.1 full source (Claude). Common ancestor: HF7.5; integrated the HF7.5.1–HF7.8 changes from the previous release branch, without replacing Claude's unrelated changes.
- HF9: preserve guest/staff navigation, friendly text, searchable leave teacher selector, selective reset of stale leave-task drafts, and translations.
- HF10: preserve bulk substitute constraints (skip/overwrite/cancel, batch deactivation), sidebar wrapping, and existing SQL migrations. Preserve Claude's HF8 schedule-storage migration unchanged.
- Restore HF7.5.1 typed daily task grouping; restore HF7.6 workday FREE-only leave, calendar-suppressed homeroom correction, normalized FREE response handling, and detailed WhatsApp permission message. Restore corresponding migration and verifier files, not automatically applied.
- Merge overlapping management analytics implementations into ONE column, `Persentase JP Mengajar (Non Tugas Sekolah)`. Effective teaching / (effective teaching + personal + unclassified teaching absence). School-duty-only, including effective teaching zero, gives 100% administratively; no activity gives N/A. Sorting and CSV use this same column independent of selected leave type. Homeroom remains in management attendance/day and separate homeroom/other absence metrics. IMPORTANT: the existing V3.18 and RC1.2 SQL excludes JP0 from instructional JP and teaching-percentage denominator; this is unchanged. Counting JP0 in those percentage metrics would require a separate consistent SQL change on both sides (including virtual homeroom duties).
- HF7.8 Badal: count unique active teaching slots JP1–6 per teacher/date; exclude homeroom from workload and projections, not from attendance, leave or coverage. Overlapping classes/badal do not double count; conflict and existing companion policies remain.

## Database and installation
No new SQL is authored for HF10.2 itself. Relative to HF10.1, the missing HF7.6 migration is restored. Check deployed migration history before running anything; only apply missing migrations after backup and staging testing, in chronological order:
1. `supabase/migrations/202611170001_v3_20_rc1_7_1_hf7_6_workday_free_leave.sql` (if absent; read-only verifier in supabase/verifiers).
2. `supabase/migrations/202611250001_v3_20_rc1_7_1_hf8_schedule_version_storage.sql` (Claude: slim snapshots; deferred finalization; duplicate hash; retention RPC; modifies rollback; needs dedicated staging tests before live adoption).
3. `supabase/migrations/202611280001_v3_20_rc1_7_1_hf10_bulk_substitute_constraints.sql` (Claude: batch restriction RPC and column; required for bulk functionality).
Do not run the destructive prune examples or schedule pg_cron automatically. Claude's retention defaults (30 latest / 60 days / Jakarta date) differ from the manually audited archive policy (50 latest / daily UTC / protect non-incidental operations). Prune is not an archival mechanism. Deferred snapshots and rollback compatibility (old and new snapshot schemas, concurrent writes, dated times, deleted rows) require real DB testing. If HF8 is installed, new snapshot_hash column means the old archive restore INSERT SELECT * should use an explicit column list instead. No live DB connection or changes were performed during merge.

## Validation
Node 22 TypeScript strip-types + extension resolver: 44/44 targeted tests pass. Full registered test suite in this environment: HF10.1 baseline 635 pass / 4 fail; HF10.2 merged 650 pass / 4 fail (same four failures: domain-baseline TSX loader limitation and v3-13-admin-master-data missing Supabase dependency, plus old RC3.4 datedSlot and RC4.2 RPC source assertions). No new failures detected. 294 TS/TSX syntax parses, zero syntax errors. Not a full application typecheck or Vite build: npm ci offline fails because @supabase/supabase-js is not cached; run npm ci, npm run lint, npm test and npm run build on deployment machine, then browser and DB UAT. Treat as staging candidate.

## UAT
- Badal: combined classes = one JP, 6 JP plus overlapping badal remains 6 with existing conflict warning; homeroom still assignable but adds zero to day/week and projections.
- Management: school duty only = 100%, personal/unclassified decreases score, no activity = dash, category filter independent; CSV has exactly eight columns. Homeroom remains in management attendance metrics, not instructional JP percentage under existing SQL.
- HF7.6: FREE-only working day can submit with no fictional substitute; check WA reason and duration; task grouping retains full session shape.
- HF9 guest/staff navigation and leave form; HF10 bulk restriction conflict handling and batch deactivation; HF8 storage separately if installed.

PERSONAL includes unchanged .env.local from uploaded HF10.1 (identical to prior HF7.8). SHAREABLE and PATCH exclude .env.local. PATCH is relative to HF10.1 and contains changed/new files under e-jadwal-v3.20/. Extract in separate folder; never commit PERSONAL credentials.
