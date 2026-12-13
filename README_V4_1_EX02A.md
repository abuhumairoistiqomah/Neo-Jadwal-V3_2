# NEO JADWAL V4.1 — EX02A / Excel Import Engine

Baseline: EX01B.1 (including its test fix and v0.2 Matrix template). No SQL migration in this release. EX01A and EX01B migrations must already be installed. No publication, automatic exam mode, committee login, exam leave or Badal activation yet.

## Installation
Use the patch over EX01B.1, or extract a fresh full source. PERSONAL preserves the baseline `.env.local`; never distribute it. SHAREABLE omits it. Run `npm install` (the inherited lockfile lacks the xlsx dependency already declared in package.json), `npm run lint`, `npm run test:exam`, `npm test`, `npm run build`, `npm run dev`. Windows PowerShell may use `npm.cmd`.

## Workflow
1. Login as existing ADMIN/WAKASEK. Create/select a DRAFT event under Ujian > Periode Ujian.
2. Ujian > Import Jadwal Ujian. Download the existing v0.2 matrix or use a compatible `ori` worksheet. Upload `.xlsx` (max 5 MiB) or paste the matrix as tab-separated text. The Excel file is read locally; it is not uploaded to Storage. Only normalized draft JSON is sent to Supabase when saving.
3. Select each populated weekday's date inside the event. A unique matching date is preselected; multiple possible dates require a manual choice. Empty day blocks and empty session rows do not create active sessions. For events longer than one week, repeated weekday blocks may map to different dates. The legacy extra numeric column is supported; session numbering follows time-row order, not legacy numeric labels. Explicit HR / HOMEROOM or S1–S99 prefixes before a time range are supported; HR is not counted as invigilation.
4. Resolve ambiguous/unmatched active teacher names and class identifiers against master data. Exact normalized full/short/legacy names and registered aliases are used; no fuzzy automatic matches. Manual mappings are local to this import only. Review resolved full names and class display names in the preview. If a cell has unsupported syntax, correct the workbook/paste and re-read it.
5. Correct blocking errors. WAITING is permitted only for an existing subject without a supervisor, or a subject followed by `(WAITING)` (also TBD / BELUM TERISI). Blank cells mean no exam. Standalone WAITING is not a valid subject. Excel formula errors and missing caches are blocking. Formula cells use the saved cached values; no Excel recalculation is performed.
6. Review preview (40 assignments per page) and existing/new slot counts. First 100 diagnostics are displayed with the total; fixing them reveals remaining diagnostics. Confirm replacement and save. Save is a full replacement of the selected DRAFT, not an append or merge. The existing EX01B RPC checks staff role, event state, exact revision and normalized data in one database transaction. Refresh reads the new summary. If another administrator changes the draft, reload and repeat review; no force overwrite.

## Examples
`FIQIH (RAZAQ)` → FIQIH for every class in the room header, one supervisor.
`FIQIH` → real exam, WAITING supervisor.
`AQIDAH (7 AE 2, 8 AE 1) B.INDO (9 MQ IKHWAN) (HAIKAL)` → three class/subject pairs, one room-session supervisor.
`AQIDAH (7 AE 2 & 8 AE 1)` → explicit class subset, WAITING supervisor.
Blank cell → no assignment.

## Design and safeguards
- Uses separate event-scoped tables and existing `ejadwal_replace_exam_draft_data_v1`. No writes to regular schedule, teacher master, class master or alias table. No raw workbook storage, no public read API.
- The selected event list and summary must agree on the revision (including microseconds); saved draft must match the expected revision. No writes until blocking errors are resolved and both confirmation steps completed.
- The master fetch uses three existing scoped reads (teachers, classes and teacher aliases), paginated if needed, only when a matrix is read. It is reused within the mounted importer; reload to update master data. No new regular startup requests/polling or npm dependency. XLSX is dynamically loaded when uploading a file. Paste uses a quoted TSV parser.
- Same class can be split across rooms, but must have the same subject for the same date/session; classes must belong to that day's room header. One supervisor per room-session. A teacher in two rooms in the same session, overlapping session times, invalid dates, duplicate room headers and unresolved IDs block save. Limits follow the EX01B RPC; the client applies a conservative 3.8 MB JSON cap.
- Physical room mapping remains null; cross-context KBM, approved leave and official duty conflicts, gender restrictions and publish checks are NOT implemented in EX02A. Do not use draft results as official assignments yet.
- Header classes for populated days are included even if that room has no exam, and repeated room codes are unioned at event level. Actual slot subjects preserve the per-day header restriction. No schedule data outside the selected event is replaced.
- Static UI labels are translated ID/EN/AR; detailed parser/server diagnostic strings are currently English. Full UI browser validation is pending.

## Verification performed in this environment
- 75/75 tests across all v4*.test.ts (offline TS transpilation and Node test runner), including 15 new EX02A tests.
- Isolated TypeScript 5.8.3 strict semantic check of EX01A/EX01B/EX02A domain tests and their dependencies: PASS. All TS/TSX source transpilation: zero syntax errors.
- Original supplied `ori` workbook cached values extracted with openpyxl and fed to parser: five day blocks, 42 room columns per block, 4 populated sessions, 80 nonempty assignments. Using synthetic master IDs derived from workbook tokens, 39 assigned and 41 waiting, 252 class/subject pairs, no blocking errors. Not actual Supabase teacher identity verification. Blank template correctly fails with no exam assignments. The XLSX JS runtime was not executed here.
- Full React typecheck, npm test suite, Vite build, file upload in React, authentication and RPC writes on Supabase were NOT executed (npm dependencies unavailable in offline cache). Local/staging validation is mandatory before production. No production data touched.

## Rollback
Restore EX01B.1 source; no SQL rollback needed. Any data imported into EX01B tables remains there. Re-importing another file replaces only its selected draft, so keep the source workbook for recovery. Do not run previous destructive rollback scripts when exam data exists.
