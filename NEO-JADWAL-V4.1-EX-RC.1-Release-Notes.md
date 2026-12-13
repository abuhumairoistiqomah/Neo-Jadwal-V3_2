# NEO JADWAL V4.1 — EX-RC.1
Baseline: EX-BETA.3B. Candidate for staging/UAT, not certified STABLE.

## Changes
- Approved exam leave confirmation and dua use `ustadz` (IKHWAN) or `ustadzah` (AKHWAT) from the selected teacher's directory metadata, not name inference. Unknown or absent gender uses neutral wording. English and Arabic translations included. No `Anda` in exam leave workspace. Other Mode Normal wording intentionally unchanged.
- Version metadata 4.1.0-ex-rc.1 in package and lock file. test:watch now includes 3B and RC tests. Existing 3B copy assertion updated to test the three replacement variants, not removed.
- New read-only SQL_VERIFY_V4_1_EXRC.sql checks current database grants, staff guards, RLS, duplicate pending, hotfix and timing mappings. No new migration; no changes to tables, RPC implementation, historical data or cache. A FAIL must be investigated, not bypassed.

## Evidence from offline environment
- V4 regression 275/275 (6 new tests). Syntax transpile 387/387 TS/TSX. Strict tsc for examLeave.ts and translations.ts passed.
- Broad offline run of all src/__tests__/*.test.ts using TypeScript CommonJS transpile, relative .ts imports remapped to .js, import.meta.url mapped to original source paths, empty import.meta.env (no live backend). Baseline 936/951, RC 942/957; same 15 failures by name. This is not npm test with installed dependencies.
- Six file-level failures missing React or Supabase package. Nine existing assertion failures:
  - admin shell has scrollable navigation and Supabase runtime paths
  - Dashboard uses slot contact and blocks past-date contact even in stale browser
  - RC3.4.8 guest schedules are loaded from a Supabase RPC, not GAS
  - staff-only RPC, no anon access, and safe public WA shortcut
  - RPC v2 retains staff checks, uses stored request type and restricts anonymous access
  - RC3.4: UI, Supabase RPC and SQL migration are wired to dated-time fields
  - V3.16.3: every existing admin route is preserved and grouped logically
  - V3.16.3: desktop, collapsed desktop, and mobile share section metadata
  - RC4.2: general no-substitute picker and authoritative atomic mixed-write RPC
- Full npm lint attempted: unavailable modules/types. npm build attempted: vite not found. SQL verifier not executed (no PostgreSQL connection), browser, live role access, concurrent submission, latency and egress untested. No production changes.

## Install & release gate
1. Extract PATCH over EX-BETA.3B, or use personal full source. Preserve .env.local. Share only SHAREABLE.
2. Ensure all EX-BETA.3B migrations and prior migrations already applied. No new migration for RC. Run SQL_VERIFY_V4_1_EXRC.sql as postgres on staging; require PASS and investigate individual false fields. Repeat after deployment. Earlier 3B smoke test is staging-only, rollback; do not run destructive scripts on production.
3. npm.cmd ci; npm.cmd run lint; npm.cmd run test:exam; npm.cmd test; npm.cmd run test:319; npm.cmd run test:320; npm.cmd run build. Investigate failures; do not weaken assertions merely for green status.
4. UAT using real guest, exam committee, admin and wakasek accounts: direct guest mutation denied, teacher WA submission dedupe across tabs/devices, approve/reject/retry, status only public, male/female/unknown greeting, no regression to normal leave, actual WA clipboard and mobile. Guest can still select another teacher without authentication; human WA verification remains the accepted risk. Staff/committee exam logs have existing role-specific access, not changed.
5. Test import v0.3, overlay after leave/Badal, interval clashes, controlling, numeric room sort, dashboard next scheduled date, effective roster/BC, normal schedule and permissions. Measure existing RPC response time/size via browser network and Supabase metrics before/after in staging. No new requests, polling or database writes from salutation. No measured performance claim.
6. Promote to STABLE only after full build, regression, live SQL and role/concurrency tests, device UAT and acceptable performance. Rollback frontend to 3B is possible (same DB schema).
