# EX-BETA.3A.1 — Session Timing Overlay

Baseline: EX-BETA.3A (migration 202612060007). Staging candidate, not production-certified.

## Design
- Preserve existing logical session identity (S1, S2, S3), all exam slots, leave, Badal and controlling records. An overlay row stores four group clock values and controlling-group overrides per event/date/base session.
- Existing split editor RPC updates only timing configuration, event version and audit log; no conversion of session keys, no history-based blocker. A published change needs review and optimistic version validation. FINALIZED remains locked.
- Virtual timing_code labels such as S1I/S1A are for read/display and interval checks only; mutation keys remain S1. Class group follows master class metadata and suffix, not teacher gender or room number. Mixed/unknown group requires correction. Numeric room ordering in preview.
- Public schedules, calendar, Badal candidate day, leave scope, controlling, analytics, logs and BC use effective clocks. BC remains grouped by logical session. Count of supervision/Badal stays session-based; duration and conflict checking use actual minutes. Existing S1 leave covers both groups. No new group-specific leave submission selector in this release.
- Same logical session uniqueness rules remain (one supervisor assignment per teacher per session); real cross-session time overlaps are rejected. An approved leave overlapping the new effective clock may make a duty waiting; historical rows remain intact.
- Template Excel v0.3 unchanged. Timing configuration persists across normal v0.3 reimport of the same logical session; existing import protections remain. If an ambiguous controlling area is recreated by reimport, the new controlling ID may require group resolution; use an explicit Ikhwan/Akhwat area instead. Legacy physical S1I/S1A created before this release are supported but not automatically merged. Shared/split configuration changes may need to be applied in a non-conflicting order.

## Installation (staging first)
1. Back up database and source. Verify EX-BETA.3A migration 202612060007 already installed. If not, apply the EX-BETA.3A migration first. Do not apply obsolete EX-BETA.3 migration or rerun the old verifier after 008.
2. Run `202612060008_v4_1_exbeta3a1_timing_overlay.sql` as postgres. It is transactional. No existing data rewrite. New private RLS-protected table and views; existing RPCs replaced.
3. Run `SQL_VERIFY_V4_1_EXBETA3A1.sql`. Expect PASS.
4. On staging only, run `SQL_SMOKE_V4_1_EXBETA3A1.sql`. Synthetic fixture uses two active class groups and three active teachers; all fixture changes roll back. It tests actual effective views, public read, history equality and conflict assertion, not staff RPC authentication. Expect PASS. If script errors, issue ROLLBACK in the session. Do not run against production.
5. Apply patch to EX-BETA.3A (or use personal full source). Run npm install/ci as appropriate, npm run lint, npm run test:exam, npm test, npm run build. Deploy updated frontend with matching migration; hard refresh clients.
6. UAT: split existing S1 with real leave/Badal, check same records remain and correct effective clocks; change clock again; check BC, schedule, controlling, candidate unavailable/available, recaps, two supervisors, same-group overlap rejection, reimport preserving overlay, normal mode, role restrictions and mobile. Inspect audit log and database before/after. No automatic migration rollback is supplied because dropping timing overlay after use would discard configured times. Restore from verified backup if necessary.

## Validation performed offline
- 247/247 targeted V4 tests passed (11 new); 384 TS/TSX files transpiled without syntax errors using global TypeScript 5.8.3. Strict domain typecheck passed. Offline transpilation is not a full project typecheck.
- Full npm lint/typecheck and Vite build blocked by missing project dependencies (React, Vite etc.). PostgreSQL migration, verifier, smoke, actual RPC permissions, concurrency, clipboard, browser and production performance NOT executed or verified here. No change applied to production.
- No new startup polling/request or npm dependency. One extra small timing record per configured session; additional SQL joins/interval computation. Actual latency/egress not benchmarked.
- EX-BETA.3B unified leave workflow is outside this release.
