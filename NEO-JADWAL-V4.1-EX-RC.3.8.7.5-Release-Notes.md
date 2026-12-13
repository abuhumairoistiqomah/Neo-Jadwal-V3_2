# EX-RC.3.8.7.5 — Temporary Class Bulk Import
Baseline EX-RC.3.8.7.4. Requires prior migrations through EX-RC.3.8.7.3.

## Install
1. Back up Supabase, apply `EX-RC.3.8.7.5-01-Migration.sql` in staging, run read-only verifier and staging smoke/rollback. After passing, apply migration to production and deploy source.
2. Extract PATCH into installed 3.8.7.4 root. Use existing installed dependencies. `npm run lint`, `npm run build`, `npm run test:exam`, then deploy or `npm run dev`.
3. Data dan Impor → Kelas Sementara → Impor Kelas Sementara. Select Yes for normal JP, upload the separately supplied prefilled workbook, check preview (14–15 December 2026, four classes, 30 sessions, 60 supervisor assignments), map any unrecognized names to real active teacher IDs, then confirm. SQL creation is atomic; do not reimport after success. Duplicate class names are rejected instead of overwriting existing records. Use existing edit workflow for previously created classes.

## Changes
- Existing ori day-marker structure with explicit ISO date in C of each day row; class headers ending IKHWAN/AKHWAT; JP1–6 only, blanks omitted. Date must match weekday. Normal mode validates real gender-specific school timing; custom uses file times. New classes created together with exact date-specific incidental sessions, no regular schedule changes.
- Reuses teacher master alias resolver; preview shows all resolved supervisor names and dates; live schedule/leave/constraint warnings checked again before writing. Concurrent stale version rejected. No new prohibition on admin overrides of operational conflicts outside the batch; intra-batch overlapping assignments rejected, not silently treated as combined classes.
- Teacher selectors show target JP/time, occupied JP list, effective duty mapel/class, Badal/leave, daily and weekly JP. Normal mode checks same JP as well as actual overlap; custom checks actual time. All supervisors in temporary classes, including ITBA and second teachers, are full occupied duties for existing normal Badal recommendations; class identity mapped from database metadata. Workload continues deduplicating by teacher/date/JP. Regular Homeroom unchanged. No JP0 for new temporary classes.
- Filled remedial workbook supplied separately (not published as a public static file); app can generate an empty template. Use exact supplied date, not guessed current date. No production mutation.

## Validation and limitations
- Offline test: 433/433 Exam/EX + Badal Workload (includes 10 new tests); targeted temporary tests 48/48 (included in broad test count). Strict targeted domain typecheck passed; 13 TS/TSX syntax checks passed. Actual workbook parsed 4 classes/30 sessions/60 assignments against the workbook teacher names (not actual Supabase IDs). Teacher conflict audit checked prior schedule matrix, not newer Badal/leave or physical room reservations.
- PostgreSQL execution, browser UAT, full app build not verified here. Existing lockfile from baseline does not contain xlsx although package.json already specifies it; do not rely on a fresh npm ci until lockfile regenerated using installed network dependencies. If installed app already has xlsx, patch uses same dependency; otherwise npm install (not npm ci) and verify build.
- Custom cross-period availability is covered in temporary-class selection; normal Badal recommendation continues its existing JP-index semantics. Full custom-time parity of every existing downstream menu is not claimed. SQL and full build must be tested before production.
