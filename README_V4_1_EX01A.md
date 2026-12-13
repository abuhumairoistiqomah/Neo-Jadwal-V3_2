# NEO JADWAL V4.1 — EX01A (Exam Foundation)
Baseline: V4 RC01 PERSONAL. Version: 4.1.0-ex01a.1.

## Implemented
- Last admin sidebar section Ujian, with Periode Ujian and Import Jadwal Ujian (template download only). Both routes work in mobile preview; existing menu IDs retained.
- Kalender Operasional KBM has an additional Periode Ujian tab using the same lazy-loaded draft manager.
- Staff can create/edit draft exam date ranges, list latest 100 records, reload and cancel edits. Date validation, staff-only read policy, guarded draft save RPC, optimistic concurrency via updated_at, creator/last editor metadata. No delete or publish API in this release.
- Public static template is the previously supplied draft v0.1, containing class/room references, not teacher private records. No Excel files are uploaded to Supabase in EX01A.
- New navigation and screen labels translated EN/AR. Database errors remain as returned.
- Drafts cannot switch the app automatically, cancel KBM, generate schedules, or confer access. Remaining modules explicitly marked not enabled. No committee role yet. Context switch, calendar-driven startup and separate exam cache follow when a real published schedule can be read; no change to the regular startup or cache now.

## Install
Use a separate development branch/folder, preferably a staging Supabase project with existing RC01 migrations. Run `202612040001_v4_1_ex01a_exam_foundation.sql`, then `SQL_VERIFY_V4_1_EX01A.sql` (PASS expected; structural only). Do not run rollback except to undo; rollback refuses if event data exists. Then npm install, npm run lint, npm test, npm run build, npm run dev. Existing xlsx lockfile inconsistency was not changed.

## Testing
Offline transpilation of all TS/TSX: no syntax diagnostics. Strict standalone examFoundation.ts typecheck passed. 55/55 targeted Node tests (6 new plus existing V4/legacy navigation). Test harness transpiled TS to CJS and adjusted relative .ts requires and source-read import.meta.url in generated files only. Updated old exact navigation allowlist to include the two requested routes; all original entries retained. Full npm suite, React typecheck/build/runtime, live SQL, RLS authorization attempts and concurrent writes are not verified here. SQL verifier does not prove runtime authorization; test with actual guest/teacher/staff in staging. No benchmark measurement. 

## Performance
One new table and one RPC, no triggers, polling or regular snapshot modifications. No exam table read on normal startup; only on opening draft manager. Template static download. Metadata query limited to 101 rows to detect truncation. No stored schedule copies. Draft date ranges may overlap for now; overlap rules and publishing guards must be implemented before auto mode is enabled. No audit history of every edit yet, only creator and last editor metadata.

## UAT
1. Guest cannot see admin exam routes, direct preview navigation blocked after auth resolution; SQL denies guest/nonstaff access.
2. Admin/Wakasek see Ujian at bottom of sidebar, including mobile drawer.
3. Create draft, invalid end date prevented, edit and refresh; data visible from calendar tab and sidebar.
4. Open two admin windows, edit same draft, second stale save must fail.
5. Download template and open in Excel. Unimplemented features visibly marked inactive.
6. Regular Dashboard, Badal, permission and cache still operate normally; no auto context switch even within draft dates.
