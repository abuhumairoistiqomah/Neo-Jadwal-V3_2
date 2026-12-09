# NEO JADWAL V4.1 — EX-RC.3.3
Baseline: EX-RC.3.2. Staging candidate.

## Changes
- BC Badal Ujian includes a separate PERUBAHAN JADWAL UJIAN section, grouped by original teacher or new assignment. It can be copied even when there is no Badal.
- The existing protected log RPC projects broadcast metadata only for the latest audited change of each date/session/room/supervisor position, where the net original differs from the current effective master assignment. Overlay timing and current class/subject information are included.
- Active Badal takes priority; deleted, unfilled, approved-leave, superseded and net-reverted changes are not announced. Full audit remains in the log. No Badal records are generated, no change to workload statistics or roles.
- Scope is the selected exam date, not the date the edit was made. All qualifying compatible SLOT_SAVE/SLOT_SWAP/SLOT_DELETE history for that exam date is considered; draft edits may be included once published. Bulk imports are not projected. No sent-message tracking: if a previous announcement was already distributed, manually communicate corrections for reverted or removed assignments. A return to original is not a new net change. If a bulk import supersedes the final audited teacher, the old audit is suppressed; imports are not reconstructed.
- Existing RPC without enriched metadata safely continues normal Badal-only announcements. Apply SQL migration to enable the new section. No new tables, RPC endpoints, polling, extra request, or dependencies.

## Validation (offline)
- 308/308 V4 tests pass (6 new), 6/6 CSV HF1 regression tests pass.
- 396 TS/TSX files transpile without syntax errors. Strict typecheck of broadcast/operations domain passes.
- PostgreSQL migration, verifier and staging smoke test not executed here (no PostgreSQL runtime); full build and browser UAT not verified (dependencies unavailable). Test locally before production.

## Deployment
1. Back up staging. Apply `202612090003_v4_1_exrc33_schedule_change_broadcast.sql` after RC3.1 migration.
2. Run `SQL_VERIFY_V4_1_EXRC33.sql` then staging-only `SQL_SMOKE_V4_1_EXRC33.sql` (synthetic data, rollback).
3. Extract full PERSONAL or use patch from RC3.2. `npm.cmd ci`, `npm.cmd run lint`, `npm.cmd run test:exam`, `npm.cmd run build`.
4. UAT: standard Badal; changes only; mixed; two-way swap; quick add; repeated edits; active Badal and leave; reversal; timing overlay and date scope; committee read-only; actual WhatsApp copy.
