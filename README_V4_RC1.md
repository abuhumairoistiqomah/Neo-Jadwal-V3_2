# NEO JADWAL V4 — Release Candidate 01
**TRACE: Responsive Stabilization & Release Gate**

Baseline: exact `NEO-JADWAL-V4-Beta01-Full-Source-PERSONAL.zip`. User-reported Beta 01 UAT 21/21; Alpha 02–05 UAT 65/65 (86/86 cumulative reported checks, before this RC). Release Candidate is not a claim of production readiness.

## Fixes
- In Dashboard > Jadwal Harian Kelas, the calendar detail previously placed the fixed-width/non-shrinking label and the event description side by side even on 360px. The description could extend beyond the inner card and trigger horizontal scrolling. The dedicated calendar detail layout now stacks label and content on mobile (<640 CSS px); desktop retains the horizontal layout. The content has `min-width:0` and wraps even long unbroken words. All event names, types, and descriptions remain available.
- Scope responsive constraints to the teacher/class dashboard timelines, including empty periods, long subject names, teacher badges, replacement notices, task buttons, and special notes. Reduce the timetable panel/card padding and timeline indent on mobile; move the indicator dot with the indent. Do not clip or hide overflow at page level. Special notes wrap instead of truncating.
- Calendar announcement cards and teacher identity cards receive width and wrapping safeguards. Existing status colors, timetable calculations, actual dates, daily hide/reset behavior, and operational actions are unchanged.
- Internal npm release version is `4.0.0-rc.1`; package name remains unchanged for compatibility. Lockfile version metadata is aligned; dependencies are unchanged. The pre-existing `xlsx` mismatch in the dependency lock remains; run `npm install` to reconcile it before building.
- Four new source contract tests included in `npm test` and `npm run test:watch`. Optional reproducible browser layout fixture `ops/verify-v4-rc1-layout.py` (Python Playwright and Chromium, not required by the app). It uses the exact RC CSS rules and a matching HTML structure with approximated Tailwind utilities, not the actual React runtime.

## Verification
- Offline full configured test list via Node test runner and TypeScript transpilation loader: Beta 01 recorded 697/705; RC01 701/709. All four new tests pass. The identical eight failures remain in both: six missing React/Supabase-dependent test files and two existing assertions (RC3.4 dated-time wiring; RC4.2 legacy atomic mixed-write RPC). No new failure in this comparison. The baseline counts are from the preceding Beta run; failure names were compared with its retained log.
- Targeted V4 Alpha02–05, Beta and RC tests: 45/45. TypeScript syntax transpilation for Dashboard and new test: 2/2.
- Chromium layout fixture: 21/21 combinations (320, 360, 390, 430, 640, 768, 1440 CSS px x ID/EN/AR sample content), including extremely long unbroken text. Checks inspect scroll/client widths on the cards and page and assert responsive detail orientation. The intentionally stressed baseline fixture reproduced overflow, and RC fixture did not. The fixture is not a screenshot or end-to-end rendering of the production app.
- Domain, repositories, SQL migrations, App routing, Mobile Preview, Analytics and all HF11 source files unchanged byte for byte. No new request, polling, SQL, dependency, or DB storage introduced.
- Full TypeScript typecheck, standard npm suite, Vite build, real React browser rendering, actual Supabase read/write, and production latency/egress benchmark are NOT verified here. npm dependencies are unavailable (empty cache). No deployment/database actions performed.

## Installation and final release gate
Use a separate branch or folder. If installing PATCH, extract into Beta 01 project root and overwrite matching paths. PERSONAL retains original `.env.local`; SHAREABLE and PATCH exclude it. Never publish PERSONAL.

No new SQL migration. Previously installed Alpha 05 and HF11 SQL remain required.

```powershell
npm.cmd install
npm.cmd run lint
npm.cmd test
npm.cmd run build
npm.cmd run dev
```

Check the specific ASAS SD 2026/2027 event in Dashboard > Kelas at 360/390/430 px; confirm full title, type, notes and task buttons remain visible without horizontal page scroll. Also check Dashboard > Guru and long event notices in ID/EN/AR, plus desktop layout. Check combined-class quick edit, Badal, daily notice, weekend analytics and schedule exports in staging. Confirm role gates and preview switching.

For production benchmark, measure cold initial load and warm navigation on the same account, date, network and device in Beta and RC. In browser DevTools Network record Fetch/XHR count, transfer and duration, and use `performance.getEntriesByType('measure').filter(e=>e.name.startsWith('ejadwal:'))` to inspect HF11 measures. Record at least three runs per scenario. RC does not claim a measured latency reduction. Do not mark Stable until the standard toolchain and local UAT pass (or any remaining failures are explicitly investigated and accepted).

## Rollback
Restore Beta 01 source/redeploy Beta 01. No DB rollback for RC01.
