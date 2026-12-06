# NEO JADWAL V4.1 — EX06.7
## Natural numeric exam room ordering
Baseline: EX06.6. Frontend only; no SQL migration.

- Sort public exam directory room codes and manual exam editor room codes using a shared numeric-aware comparator (ROOM 1, ROOM 2, ... ROOM 42).
- Apply the same room comparator to public exam schedule rows after date and start time, preserving existing controlling tie-breaker and room grouping.
- Preserve original room strings, including leading zeros and nonnumeric room labels; no rename, ID migration, deduplication, import format change, or additional RPC.
- Scope is exam schedule display and room selectors, not regular timetable or operational log ordering.

## Verification
204/204 targeted V4 tests passed (3 new tests) using global TypeScript transpile loader. Strict standalone TypeScript check of the new comparator passed. Full project typecheck, Vite production build, browser UAT and live Supabase are not verified in this environment. No production changes.

## Install
Extract PATCH over EX06.6 or use matching full source. No SQL. Run npm.cmd run lint, npm.cmd run test:exam, npm.cmd run build and npm.cmd run dev.
