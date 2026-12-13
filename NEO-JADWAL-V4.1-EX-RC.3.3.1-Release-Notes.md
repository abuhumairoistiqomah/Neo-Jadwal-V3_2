# NEO JADWAL V4.1 — EX-RC.3.3.1
Baseline EX-RC.3.3. Staging hotfix.

## Findings and changes
- Prior SQL deliberately excluded effective reversals (A → B → A), even if B may already have been announced. Latest valid reversal now announces B → A. When initial teacher is known and differs from final teacher, preserve the existing net-change message; otherwise use the latest previous teacher. No duplicate Badal records or changes in workload statistics.
- Older RPC responses were accepted without warning. New projection version marker, count of eligible changes, exclusion status for each audit record, and message preview are shown in Log Izin & WA. Read-only committee rights retained. Existing RPC endpoint reused; no extra requests or polling.
- Only current effective master assignments from compatible audit actions SLOT_SAVE/SLOT_SWAP/SLOT_DELETE are announced. Active Badal, approved leave, inactive slot, removed assignments and mismatching audit are excluded. Bulk imports remain outside the audit projection. No sent-message tracking; changes previously communicated may require a manual correction.
- Exact production cause is unconfirmed because no live database access. Diagnostic SQL is read-only and preconfigured for 10 December 2026. If no rows, compatible audit was not found for that date. No need to recreate existing edits if audit is intact.

## Validation
- 313/313 offline V4 tests (5 new), 6/6 CSV regression tests; 397 TS/TSX syntax transpile; strict domain typecheck passes. SQL verifier and staging smoke (actual SLOT_SAVE writer, effective reversal, leave, Badal, mismatch) prepared, not executed: no PostgreSQL runtime. Full build/browser UAT still unverified.

## Deploy
1. Back up staging and install migration `202612090004_v4_1_exrc331_schedule_change_broadcast_fix.sql` after RC3.3 (or RC3.1 with all earlier prerequisites).
2. Run verifier and staging smoke; run diagnostic against affected database if needed. Do not run synthetic smoke in production.
3. Extract full PERSONAL, npm ci, lint, test:exam, build; open Log Izin & WA, select 10 December, refresh, check ready count and preview. No new DB table or data mutation in migration.
