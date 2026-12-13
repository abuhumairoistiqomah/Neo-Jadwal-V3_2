# NEO JADWAL V4 — Beta 01
**TRACE: System Integration & Responsive Preview**

Baseline: `NEO-JADWAL-V4-Alpha05-Full-Source-PERSONAL.zip`, with user-reported Alpha 05 UAT 19/19. Alpha 02–05 UAT total 65/65 reported by the user. No Alpha 05 SQL migration is repeated if already installed.

## Changes

### Mobile Preview
- Footer button on top-level desktop/tablet app (768 px and wider) opens a same-origin preview shell. The default iframe width is 390 CSS px, with 360 and 430 px presets. The frame fits the available browser width/height; height is capped at 844 px.
- The iframe uses the actual React app and actual media query viewport. The outer shell does not load App or a Supabase client. The normal app bootstrap is now a dynamic import with a loading/error fallback; ordinary initial JS chunk loading may differ.
- Preview passes only an allowlisted page ID via `neo-page` and view mode via `neo-view`. Tokens, fragments and other query flags are not copied. The existing auth checks, page authorization and RLS still apply. Same-origin iframe uses existing stored session and selected teacher.
- Parent accepts messages only from its own iframe and same origin. Frame navigation updates the outer URL without remounting the frame. Return via toolbar or footer, with confirmation before navigation. Switching width does not change the iframe src.
- This is LIVE data, not a sandbox. Entry/exit reloads the app and normal Supabase initialization runs again. Save work first. Menu and global selected teacher are restored; per-page draft forms, active sub-tabs, local filters, workspace choice and scroll position can reset. Desktop input method, device pixel ratio, keyboard and OS-specific rendering are not emulated. Same-origin iframe must be permitted by deployment headers.
- The new labels are translated to English and Arabic; the outer toolbar follows locale changes made inside the frame. No persistent preview preference, no new database polling or storage.

### Guru-hari analytics
- In the daily (Mingguan) chart and period detail table, Saturday and Sunday buckets are hidden by default. Real zero weekdays are kept. The displayed bar maximum is calculated from the visible buckets.
- Checkbox `Tampilkan Sabtu–Minggu` restores all days, with no data refetch. A notice identifies any hidden recorded weekend teacher-days. Weekend-only date windows have an explicit empty state rather than a misleading zero bar.
- The full report is untouched: total teacher-days, ranking, denominator and ratio, previous-window comparison, monthly/semester/yearly aggregates, and CSV still include all recorded data. Weekend duties/leave are not erased. The chart filter is a presentation choice, not a change in reporting definition. Holidays falling Monday–Friday remain visible.
- Technical chart explanation is moved to InfoHint. The trend and ranking panels no longer stretch to equal heights unnecessarily.

## Installation
No new SQL migration. Use a separate branch/folder or staging first. If using PATCH, extract into Alpha 05 root and overwrite matching paths. PERSONAL preserves original `.env.local` byte for byte; SHAREABLE excludes it. Never publish PERSONAL or personal environment credentials.

```powershell
npm.cmd install
npm.cmd run lint
npm.cmd test
npm.cmd run build
npm.cmd run dev
```

## Verification in this environment
- Full configured test list compared with exact Alpha 05 baseline using Node test runner + TypeScript transpilation loader (not the standard npm toolchain): baseline 688/696; Beta 697/705. All 9 new tests pass. The same 8 failures are present in both: 6 test-file failures due to missing React/Supabase dependencies and 2 pre-existing source assertions (`datedSlot` and legacy `ejadwal_save_inval_bundle_v319_rc42`). No new failure in this comparison; do not interpret as a full release-gate pass.
- Targeted analytics/date/translation/preview tests: 27/27.
- Strict isolated typecheck of the two changed/new domain helper files passed; syntax transpilation diagnostics for all 8 changed/new TS/TSX files passed.
- Chromium isolated layout fixture uses the exact Beta preview CSS and a srcdoc iframe: actual iframe innerWidth 360/390/430, responsive media matches, state retained on width changes; outer viewport 1024/768/320 fits. 6/6 checks passed. Browser policy blocked HTTP navigation for a full route fixture; actual same-origin app navigation, iframe auth, real Supabase access, React runtime, deployment headers, full typecheck and Vite production build are not verified here.
- Source check: repositories, SQL migrations, previous business logic (except presentation helper added), Alpha 01–05 code paths retained; no production database or deployment changed.

## User acceptance test
1. Desktop footer Preview Mobile; current main menu and selected teacher restore.
2. Preview width 360, 390 and 430; mobile nav, modal and responsive forms; switching widths preserves local state.
3. Return to desktop from toolbar and frame footer, with confirmation; cancel leaves view unchanged.
4. Guest and staff role/session behavior, including login/logout and permissions. Check no duplicated active App/network polling.
5. Guru-hari daily dates exclude weekends by default; weekday zeros remain; toggle restores dates without refetch.
6. Verify range containing only weekends and nonzero recorded weekend data; verify full CSV and totals/ratios/ranking remain intact.
7. Monthly/semester/yearly and category filter; InfoHint, languages, and Alpha 05 regression (combined rooms, Badal step labels), calendar notice, schedule PNG and cache.

## Rollback
Restore Alpha 05 files / redeploy Alpha 05. No database rollback for Beta 01.
