# E-Jadwal V3.20 RC1.7.1 HF10.3 — Permission Statistics

Base: HF10.2.2 PERSONAL. Employee identity and daily permission RPC SQL were released separately before this UI update. This release adds the shared staff-only summary and UI.

## Install order (production)
1. Employee ID migration 01 and verifier 02 were applied previously; do not rerun the production-specific mapping if already complete.
2. If SQL 04 (daily permission patterns) has not been installed, install it first and run verifier 05. It is also included in `supabase/migrations/202612030002_v3_20_hf10_3_permission_patterns.sql`.
3. Run SQL 06 (`supabase/migrations/202612030003_v3_20_hf10_3_permission_statistics.sql`) and then read-only SQL 07 (also in `SQL_VERIFY_HF10_3_PERMISSION_STATISTICS.sql`). Expect anon=false, authenticated=true for the guarded summary; raw RPC authenticated=false, backend=true; duplicate_teachers=0, invalid_breakdown=0, matches_raw_patterns=true. The verifier uses a transaction-local staff JWT context in SQL Editor; actual staff and non-staff UI access must still be tested.
4. Use the new source/patch and run npm.cmd run lint, npm.cmd test, npm.cmd run build before deploying Vercel. For a new database, migration 202612030001 creates only the nullable employee_id schema/index; identity mapping is a separate manual process, not bundled in source.

## Changes
- Management Analytics > Beban Operasional Guru: sortable Izin Datang Terlambat and Izin Pulang Cepat columns, plus Hari Perlu Review. CSV includes the same three columns. Existing category filter still determines visibility and old metrics, while the new event columns always use all categories within the loaded date range.
- Individual Statistic: two cards, breakdown and review count; follows loaded teacher/date range, independent of heatmap/reason filters. Guard against stale requests when switching teacher.
- Both use one staff-only aggregate RPC call per report load, no polling. Reuses existing daily pattern function in chunks of <=31 days for up to 181 calendar days, no raw daily data sent to the UI. Individual requests return only the selected teacher's summary (the raw RPC internally computes all teachers for each chunk).
- Approved and not deleted explicit permission periods only, one event per teacher/date/type. A day can have both late and early events; full-day and review records are excluded. For each event, all segment periods exclusively PERSONAL => Personal; exclusively SCHOOL_DUTY => Duty; mixed, unclassified or missing categories => Other. Total = Personal + Duty + Other. Format `5 (3/1) · Lain: 1`; count is days/events, not JP. Missing RPC/error => `—` and warning; a successful empty result => zero. Legacy/manual logs or requests without explicit period records are not inferred. A request lacking every period for a day is not returned by raw RPC; SQL 05 identifies these gaps separately. Friday working periods and calendar-derived historical status follow existing raw RPC, not frozen historical attendance.
- No changes to Badal, existing JP stats, identity mappings, leave records, or snapshot triggers. New summary allows authenticated execute but checks ADMIN/WAKASEK server-side; original HRIS RPC stays backend-only. No service_role key in the frontend.

## Validation
44/44 related Node tests passed using TypeScript stripping and extension resolver; 11 changed TS/TSX files transpile without syntax diagnostics. SQL execution, real auth test, browser rendering, full typecheck and Vite build not verified. npm ci --offline fails ENOTCACHED (@supabase/supabase-js).
