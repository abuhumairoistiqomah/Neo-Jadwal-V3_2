# E-Jadwal V3.20 RC1.7.1 — HF11.4 + HF11.3 Intelligent Cache

Baseline: exact HF11.4 release (which already includes HF11.2, HF11.1.1 and HF10.3). This is an additive forward release; do not install a source from an earlier HF11.3 branch. No HF11.4 Analytics migrations or logic replaced.

## What changed

- New private table `ejadwal_cache_versions`: 12 rows, one UUID token for each table in the shell snapshot (five master sources, seven operational sources including restrictions).
- Twelve AFTER STATEMENT triggers on INSERT, UPDATE, DELETE and TRUNCATE. They change the matching token in the same transaction as the business write. Bulk row changes touch the token once per statement. Zero-row writes may conservatively invalidate; rollback rolls back the token too. No history, snapshot storage, or cron.
- `ejadwal_schedule_read_versions_v1()` gives guests/staff two opaque group fingerprints and Jakarta date, no IDs, names, or private reasons. Direct table access and trigger function execution are revoked for guest/authenticated roles. Changes to a private field in a monitored table may still reveal that some group changed (no row details).
- `ejadwal_public_schedule_versioned_snapshot_v1()` returns a version envelope around the existing V5 public projection in one stable SQL statement, avoiding an extra startup round trip. Existing V5/V4 remain unchanged, including scoped Ajukan Izin. Only missing-wrapper PGRST202 allows live V5/V4 fallback. Other snapshot errors remain fail-closed.
- Staff refresh checks the token in parallel with current user context. For an operational refresh, all five master groups may be reused in memory for a fixed maximum of five minutes since their last full read, only with the same master token, user, roles, Jakarta date and valid server response. Operational groups and restrictions are always read live. Changed master token, expired cache, unavailable/malformed token, manual refresh, login, or master writes force full reads. No persistent cache. The pre-read token is retained, so a concurrent commit during a multi-table staff read can be detected next time; staff reads are not a single database snapshot. Existing database mutation validation is unchanged.
- Foreground version check every 60 seconds and on return to visible tab. No periodic checking in hidden tabs, during full loading, or when a login/editor/confirmation modal is open. No check when a valid version stamp has not been obtained (e.g. migration not installed). Single in-flight poll and request-generation guard. Frequent navigation does not indefinitely postpone checks.
- Changed data: guest read-only timetable/free-period/list views update the public snapshot in place without the global loading remount. Staff and interactive guest pages (including Dashboard/task actions and Ajukan Izin) display a notice to use Muat Ulang Data after finishing work. A failed actual snapshot read uses the previous fail-closed behavior. Failed version checks do not clear an existing view or certify freshness. Menu-specific datasets (e.g. Analytics, pending leave and education calendar) retain their existing independent loading; the tokens cover shell snapshot sources, not every table in the app.
- `ejadwal:version:check` and `ejadwal:public:versioned-snapshot` browser Performance API measures. No telemetry stored or sent.

## Install (after HF11.4)

1. Run `supabase/migrations/202612030006_v3_20_hf11_3_version_cache.sql` in Supabase SQL Editor. Prefer a quiet time; CREATE TRIGGER needs locks on the 12 business tables.
2. Run `SQL_VERIFY_HF11_3_VERSION_CACHE.sql`; expect PASS, 12 token rows, 12 enabled statement triggers, no missing tokens/triggers, private table and function, read grants OK, valid version, parity with V5. It reads the full public projection twice for parity; no business writes. It does not prove trigger execution or concurrency behavior.
3. Install HF11.4-HF11.3 source or patch from exact HF11.4. Run `npm.cmd run lint`, `npm.cmd test`, `npm.cmd run build`. Deploy only after checks pass.
4. Two browsers: leave a guest Jadwal Pribadi or Jadwal Kelas open, change a permitted Badal in staff (use real legitimate operation or staging), check that operational fingerprint changes while master stays the same, and that guest refreshes on next visible poll without losing selected week. For a legitimate master edit expect master fingerprint to change. On staff/interactive pages expect the banner, not auto-remount. Test hidden tab, logout/login, manual refresh and Jakarta date boundary. Compare Network and performance measurements on same tasks and network.

## Costs and limitations

Version check is a small response, but it is a NEW periodic request (roughly 60 per continuously visible hour, plus tab returns; no polling in hidden tabs). HTTP overhead, database/WAL and concurrent-write costs are not zero. Trigger updates can add row-lock contention, especially on busy coverage writes; monitor latency and deadlock/timeout logs. Token table has fixed logical row count but normal PostgreSQL MVCC/vacuum overhead. No actual production egress or timing benchmark yet. No auto-refresh of all independent menus and no selective operational subgroups in this version; guest still reads full V5 when changed.

## Tests performed offline

- HF11.4 baseline prior run 684/687 passing; this release 694/697, same three baseline failures (`domain-baseline.test.ts`, RC3.4 dated-time wiring, RC4.2 mixed-write RPC). No new failures detected in offline harness.
- 34/34 targeted tests (HF11.1, HF11.2, HF11.3, HF11.4), including 10 new tests. Repository mock tests, policy tests and source-contract tests; not actual browser rendering or database trigger execution.
- Isolated TypeScript check for new repository, public repository and version policy using a Supabase stub. Full app typecheck/Vite build not verified (npm dependencies unavailable here); syntax checked with installed TypeScript compiler.
- SQL has not been executed on live or staging PostgreSQL. Verify privileges, SQL parity and actual mutation/rollback behavior in your environment.

## Rollback

Use original HF11.4 source, then `SQL_ROLLBACK_HF11_3_VERSION_CACHE.sql`. This removes only the cache wrapper/read RPC, triggers, trigger function and metadata table, preserving HF11.4 and all school data. New frontend also has live V5/V4 fallback if wrapper missing, with full staff refresh and no version poll when no valid stamp. Do not use CASCADE or drop old Analytics RPCs.
