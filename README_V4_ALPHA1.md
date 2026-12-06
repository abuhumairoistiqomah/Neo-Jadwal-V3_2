# NEO JADWAL V4 — Alpha 01 (UI Foundation)

Baseline: V3.20 RC1.7.1 HF11.4-HF11.3 PERSONAL (uploaded archive). This is a presentation-layer alpha, not a production-certified major release.

## Contents

- Navy/orange application shell, page context, responsive global teacher search, workspace banner and shortcuts, and mobile bottom navigation.
- The existing 30 page IDs, staff/guest menu filtering, authentication handlers, route components, full manual refresh, domain logic, Supabase repositories, HF11 cache/version logic and SQL migrations are preserved. No demo data or demo role switch is added to the React runtime.
- Existing Dashboard/analytics/operation screen internals are retained for this first step. The standalone interactive HTML prototype is a separate exploration of the future layout, with simulated data and UI-only mutations; it is not a faithful data/permission engine.
- Existing trilingual labels remain, with four new translated labels. Existing school logo and font import stay as before; no new network endpoints, SQL, polling, or dependencies were added.
- Internal package name/version and dependency lockfiles remain identical to the baseline; the user-facing HTML title and shell brand identify V4.

## Try the actual React alpha locally

1. Keep an untouched backup of HF11.4-HF11.3 and use a new folder/branch. Do not overwrite production.
2. PERSONAL retains the original `.env.local` byte-for-byte; SHAREABLE omits it. Do not share PERSONAL or upload its environment file to GitHub. For a staging test, configure the staging Supabase environment instead of production credentials.
3. Run `npm.cmd install` on Windows (or `npm install` elsewhere). The original uploaded package-lock.json already omits xlsx even though package.json declares it, so run install to reconcile the lockfile locally instead of relying on `npm ci` until the lockfile is regenerated. No dependency changes were introduced by Alpha 01.
4. Run `npm.cmd run lint`, `npm.cmd test`, and `npm.cmd run build`.
5. Run `npm.cmd run dev`; open the URL printed by Vite (default port 3000). Verify guest mode, staff login/logout, teacher selection, mobile drawer/bottom navigation, all relevant routes, calendar, approvals, Badal, and cross-browser cache behavior on staging. Test keyboard navigation and Arabic display. Do not submit test writes to production.
6. No new SQL is required. Existing HF11 migrations still need to be installed as appropriate for the baseline.

## Verification performed here

- Browser: standalone HTML was exercised in headless Chromium via Playwright (HTML loaded from source because browser policy blocks file:// in this environment). 14 grouped checks passed: dashboard, assignment, approval, action counts, analytics, weekly/daily date filter, class/room/calendar, global search, sidebar collapse, role switch and form, task completion, mobile drawer, 320–1440px shell widths, and no JavaScript errors or HTTP requests. This is not a benchmark of live production.
- React source: TypeScript transpilation/syntax check passed for all 3 changed TS/TSX files. 27 targeted regression tests passed (navigation, trilingual dictionaries, guest Supabase, HF9 and UI performance). The test runner used global TypeScript transpilation with Node test runner because package dependencies were unavailable in the offline npm cache. This is not full TypeScript semantic checking or a Vite build.
- Actual React runtime, full npm tests, Vite build, real Supabase and cross-device/staff operations are not verified in this environment. `npm ci --offline` was blocked by missing cached packages. No production system was contacted or modified.

## Rollback

Return to the original HF11.4-HF11.3 folder/branch. No database rollback is necessary because SQL and business logic are unchanged.

## Patch

Extract PATCH into a copy of the exact HF11.4-HF11.3 source root and allow replacement of the included files. The patch does not contain `.env.local`. Use one of the full archives if applying a patch is inconvenient.
