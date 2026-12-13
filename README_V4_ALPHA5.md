# NEO JADWAL V4 — Alpha 05 / Intelligence Workspace

Baseline: Alpha 04 Full Source PERSONAL (user reported 20/20 UAT PASS). This release addresses three user-reported issues and completes the first presentation pass on Management Analytics (both tabs) and Individual Statistic.

## Installation order (important)

1. Back up the existing source and use a separate branch/staging database for validation.
2. Run `supabase/migrations/202612030007_v4_alpha05_combined_quick_edit.sql` in Supabase SQL Editor. This replaces the existing permanent Quick Edit v4 RPC in place; it does not modify existing schedule data, add a table, or add a new endpoint.
3. Run `SQL_VERIFY_V4_ALPHA05_COMBINED_QUICK_EDIT.sql`. Expected `status=PASS` and all flags true. This checks the deployed function definition/ACL, not write-path behavior. Stop on FAIL or SQL error.
4. Apply PATCH on Alpha 04 or extract the full source. PERSONAL preserves original `.env.local`; never publish it. SHAREABLE omits the local file. Run `npm.cmd install`, `npm.cmd run lint`, `npm.cmd test`, `npm.cmd run build`, `npm.cmd run dev`.
5. Validate the exact MQ example in staging: 07/08/09 MQ IKHWAN, same slot/time, mapel, teacher team and LABKOM, all marked Kelas Gabung. Save permanent Quick Edit and verify all three rows and effective schedules. Test unrelated room occupants and same-class duplicate in the same JP; they must still block. Verify a genuine teacher overlap still requires confirmation. Do not use production write tests without a reversible plan.

## Combined room fix

The existing editor and permanent RPC independently treated every other room occupant as a conflict. A narrow exemption now recognizes explicitly combined sessions (both edited and existing rows) with different classes, matching day/JP, exact time bounds, same canonical room ID, trimmed case-insensitive subject, and equal non-empty teacher UUID sets. Order of teachers does not matter. Unknown or ambiguous aliases are not eligible for UI exemption; unresolved database teacher IDs also prevent the SQL exemption. Unmatched occupants remain blocking; the existing class blocker, ADMIN authorization, audit log and real teacher warning confirmation remain. The audit payload now includes `shared_room_schedule_ids`. No existing rows are automatically converted to COMBINED; no auto-merge or rewrite of other classes. Dated incidental behavior and ALTERNATING policy are unchanged. If rows differ, align the actual session metadata first; do not bypass the validation. The existing server RPC remains authoritative. This is not a global rewrite of the conflict engine, a room capacity checker, or a new concurrency/locking guarantee for unrelated writers.

## Operational layout fix

`InputGuruPengganti` step number and text now have separate classes. The broad CSS selector accidentally applied fixed 24px dimensions to the translated span. Labels now have flexible width, normal line wrapping, and a mobile stacked layout. No change to workflow selection/submit guards.

## Intelligence Workspace

- Management Analytics: navy headings and selected filters, semantic KPI accents, responsive cards, full-width teacher table with sticky header/column and existing sorting/CSV/drag scrolling. Reasons remain available below the table. Existing chart series and calculations are preserved.
- Management Leave Days: consistent cards and compact help, same date ranges, denominator/rate, ranking, filters and exports. Warnings about unavailable/partial denominator remain visible.
- Individual Statistic: consistent KPI cards and panels, technical info icons for definitions, calculation methods and heatmap/chronology. Actual data-quality warnings, validity caution, discrepancies and numerical breakdowns remain visible. Print CSS restores technical notes in the report rather than omitting them.
- `InfoHint`: reusable circled information icon; hover/focus opens, click/tap pins, outside click/Escape dismisses. Portal escapes clipped table containers; constrained to viewport. Local only; no database reads. Static newly introduced labels have ID/EN/AR translations; pre-existing Indonesian technical copy is retained, not completely retranslated.

## Database and performance

No new RPC names, tables, columns, triggers, polling, or npm dependencies; one replacement of existing master Quick Edit RPC. Existing HF11 read/cache/analytics repositories and migrations are byte-identical. An extra scoped lookup of matching combined rows/teacher UUID sets is performed only inside permanent combined Quick Edit writes. Actual database execution time has not been measured. No additional analytics data is requested.

## Verification performed

- 139/139 targeted Node tests passed (including 9 new tests, Alpha 02–04, shared session matching, class/room conflicts, teacher candidate ranking, individual analytics, permission patterns and trilingual source contracts).
- 10 changed TS/TSX files transpile without syntax errors. Strict isolated typecheck of shared-session helper passed.
- Chromium CSS fixture uses actual stylesheet and equivalent translated-span markup. 21/21 combinations (7 widths 320–1505 px × ID/EN/AR labels) pass bounding box and overflow checks; print visibility checks pass. This is not a running React application test.
- No new test failures in selected suite. Full npm suite, full project typecheck, Vite production build, real React InfoHint runtime, write behavior of SQL on PostgreSQL/Supabase, and production benchmark not verified because npm dependencies and a PostgreSQL server were unavailable. Run local release gates and staging UAT. A PASS from the SQL verifier is structural only; it cannot prove actual mutation semantics.
- Original `.env.local` preserved byte-for-byte; no .env.local in SHAREABLE or PATCH. No production data was read or changed.

## Rollback

For source rollback restore Alpha 04 files/full source. `SQL_ROLLBACK_V4_ALPHA05_COMBINED_QUICK_EDIT.sql` restores the previous v4 function definition only. It does not undo schedule edits made after Alpha 05. Only use it if rollback is needed, after source rollback and appropriate backup/validation.
