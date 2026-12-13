# E-Jadwal V3.20 RC1.7.1 HF11.1 — Performance Quick Wins

Baseline: HF10.3 PERSONAL (including existing SQL migrations and attendance analytics). No new SQL, dependencies, polling, service keys or persistent browser schedule cache.

## Implemented

- 23 feature modules in App.tsx moved from static imports to React.lazy dynamic imports with Suspense. Dashboard remains eager; authorization guards retained. First navigation to a lazy page may require downloading its chunk. If a new deployment invalidates an old chunk, reload the browser.
- Staff post-write refresh mode `operational` for Badal save/delete/reassignment/reason correction, staff approved leave, leave approval/maintenance, and substitute constraints. It still reads all six operational table groups (incidentals, overrides, academic events, coverage, tasks, resources) and fresh constraints. Five stable groups (teachers, classes, rooms, master schedule, master teacher relations) can be reused only from the same staff identity/role set/Jakarta date and within 30 seconds of the start of the last full read. No sliding expiration. A full read is used if unavailable/expired, on login and explicit refresh, master edits, schedule publishing/editing, calendar changes, or other broad operations. A failed selective data read retries a full read; if refresh still fails, existing fail-closed behavior applies. No cross-user persisted cache. Cache cleared on public refresh, logout, and read failure. Existing write RPCs and validation unchanged. A concurrent master's change by another staff member may not be reflected until the next full refresh; this is not version checking. The reuse window is intentionally conservative pending HF11.3. It limits eligibility at read start, not the total lifetime of a displayed snapshot.
- Removed duplicate constraint list read from the App callback after restriction changes. Existing pre-save authoritative constraint validation remains.
- Public sanitized RPC shares overlapping identical-scope reads only (school date + shell or requested leave date). Successful/failed completed reads are not cached. Explicit manual refresh bypasses pending reads; leave form retains live fetch on date changes. Staff reads after mutations are never deduplicated with pre-mutation reads. No sharing between public and privileged staff payloads. Suppress obsolete boot effect completion in React StrictMode.
- Browser-local Performance API measurements for public RPC, staff full/selective reads and individual table-group reads (latest sample per label, no payload or IDs, no network telemetry). In DevTools Console run:

```js
console.table(performance.getEntriesByType('measure')
  .filter(e => e.name.startsWith('ejadwal:'))
  .map(e => ({operation: e.name, ms: Math.round(e.duration)})));
```

Use Network > Fetch/XHR for request count and transferred bytes. Measure HF10.3 vs HF11.1 in the same browser/network, using fresh login and repeated Badal actions both inside and outside the 30-second reuse window. The diagnostic durations are client-side read durations, not DB execution plans or time to render. The previous global loading gate is preserved; this release does not eliminate every page remount. Full scoped RPCs, cross-client version checks, and precomputation are later phases.

## Verification

- 43/43 targeted tests passed using Node offline loader, including 8 new tests. Actual repository exercised with injected PostgREST-like mock: 11 table groups full vs 6 selective, fresh operational data mapped, master change reflected on full refresh, error propagation; in-flight dedup, force bypass, TTL and identity isolation. Counts exclude constraints/auth, and fixture tables each fit one page.
- Same offline test harness across baseline and release: HF10.3 660 passed/3 failed; HF11.1 668 passed/3 failed. Same failing cases: domain-baseline.test.ts (Node offline loader cannot load TSX), RC3.4 dated-time wiring, RC4.2 no-substitute picker/mixed-write RPC assertions. Offline loader resolves extensionless TS and substitutes fail-fast stub for absent Supabase package, never contacts live Supabase; not equivalent to production npm test.
- Existing SQL, Badal workload logic, Employee ID, attendance stats unchanged. No SQL deployment needed beyond HF10.3 prerequisites already applicable.
- Full lint/typecheck, Vite production build, actual browser chunk sizes and real network latency not verified: npm ci --offline fails ENOTCACHED @supabase/supabase-js. Run npm.cmd ci (if needed), npm.cmd run lint, npm.cmd test, npm.cmd run build and browser smoke tests before deploying. Test login/logout, manual refresh, Badal save/delete/replace, approved leave, bulk constraints, class/personal/room schedule, analytics and edit modal. This is a release candidate, not production-certified.
