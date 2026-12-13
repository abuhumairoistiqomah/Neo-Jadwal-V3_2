# NEO JADWAL V4.1 — EX-BETA.1
Baseline: EX06.7. Date display normalization and integration release gate.

## Changes
- Shared `formatExamDate` displays `Senin, 07/12/2026` in Indonesian; English and Arabic use their own weekday names with the same DD/MM/YYYY order. UTC calendar-only weekday calculation avoids local timezone shifts.
- Public exam Dashboard, Personal, Class and Room schedules: period range, date options and session cards formatted. Date option values, query keys, identifiers and comparison rules remain ISO `YYYY-MM-DD`.
- Exam leave dates, period admin and importer date mapping/preview/overwrite confirmations use formatted labels. Native date controls in admin forms retain the browser/OS rendering, with a formatted day/date helper below them. CSV and WhatsApp message formats intentionally unchanged.
- Package and lockfile version set to `4.1.0-ex-beta.1`. New beta tests appended to test, test:watch and test:exam scripts.
- No SQL migration, database edits, new dependencies, request/polling or cache changes. Date labels computed locally.

## Test evidence (offline)
- V4 test group: 212/212 PASS (204 baseline + 8 new). Ran Node 22 with TypeScript transpilation loader; this is not a full npm test/runtime browser environment.
- New test group: 8/8 in Asia/Jakarta and America/Los_Angeles.
- Strict TypeScript check of date formatter and its imported domain module: PASS.
- Parsed all 375 non-declaration TS/TSX files: zero syntax diagnostics.
- Broader suite using package.json test file list: EX06.7 853/868 pass; EX-BETA.1 861/876 pass. Same 15 failing test names in both: six test files blocked by missing React or Supabase dependencies; nine legacy source-contract failures. These are not evidence of a new regression, but are not waived for production. Do not mark overall suite PASS. Old contract failures concern admin shell/navigation, guest/WA paths, staff RPC and dated-time wiring, and no-substitute picker. Investigate whether each still represents a valid requirement before changing assertions.
- Full tsc attempted, blocked by missing npm dependencies; same non-module error-code counts as baseline. `npm run build` attempted, Vite missing. Full project typecheck and actual build not verified.
- Live PostgreSQL, RLS, concurrent writes, browser UAT, actual egress/latency not tested. No production changes performed.

## Install
Extract patch over EX06.7 or use full source. PERSONAL retains original .env.local byte-for-byte. SHAREABLE and PATCH exclude .env.local. No SQL required for this release; earlier migrations including EX06.1 must already be applied. Use staging before production.

## EX-BETA release gate (local/staging)
1. Install locked dependencies (`npm ci` as needed); run `npm run lint`, `npm run test:exam`, `npm test`, `npm run build`, `npm run dev`. Record failing test names and investigate before RC.
2. Confirm Indonesian weekday/date labels across public schedule, admin leave, controlling, logs, rekap, period admin and import date mappings. Test native date selection, empty whole-period filter, language switching, and mobile widths 360/390/430 px.
3. Confirm guest/teacher and committee additive UI. Committee can read three privileged exam pages but cannot edit or approve, even via direct RPC; admin/WAKASEK retain writes. Confirm public/private data boundaries using test accounts and staging data.
4. Import into existing published event, including new date and confirmed overwrite; ensure unrelated dates, historical Badal and leave stay intact. Try a conflicting overwrite and ensure transaction rejected. Verify two supervisor positions and controlling, independent leave/Badal and fairness totals, and soft delete audit.
5. Check context switch and WIB session highlighting, refresh after administrative writes, and regression of regular schedules and leave/Badal.
6. Benchmark on staging with comparable EX06.7 vs beta data: request count, payload bytes, p50/p95 latency for dashboard, Badal, controlling, and rekap; confirm no new startup fetches. Record actual Supabase egress; no measurements asserted in this release.

## Known limitations
Native date input layout follows OS/browser; helper label always uses requested format. Historical CSV and WhatsApp contracts intentionally preserved. No redesign of underlying roles, SQL, or scheduling rules in this release. This is a beta candidate, not production RC approval.
