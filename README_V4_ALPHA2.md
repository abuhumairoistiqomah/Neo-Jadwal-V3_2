# NEO JADWAL V4 — Alpha 02 | Dashboard Revolution

Baseline: exact NEO-JADWAL-V4-Alpha01-Full-Source-PERSONAL.zip supplied in the preceding release. No database migration or dependency change.

## What's new

- Management Workspace is the default Dashboard for the existing ADMIN/WAKASEK application mode. Staff can switch to the original teacher workspace (including homeroom dashboard). Guests only see teacher workspace; the switch does not change auth or RLS. Both views are behind the existing loaded-snapshot guard. Switching views remounts the teacher Dashboard; the globally selected teacher is retained but its local date/tab can reset.
- Management cards read the existing snapshot: named teacher directory entries (including placeholders), today’s assigned/completed coverage rows with named substitutes, explicit WAITING rows, and today's missing task sessions using the existing Action Center grouping. CANCELLED and EXPIRED are excluded. All remaining coverage statuses, including NO_SUBSTITUTE and inconsistent/legacy rows, are reported separately rather than called WAITING. Coverage counts are persisted class/JP rows, not unique teachers, requests or combined teaching sessions. This is not physical attendance. Pending approvals and conflicts are linked to their official workflows; their counts are intentionally not guessed or fetched in the overview. Coverage and tasks preview up to five and four rows respectively; workflows show the full authorized queues.
- Teacher workspace consumes the existing merged Dashboard lesson cards. Counts use unique JP per category (categories can overlap); unavailable and cancelled rows are not counted as active. Warnings include conflict, leave, and calendar cancellations. The preview uses Jakarta time, checks current/next lesson only when selected date is today and all active rows have consistent class-specific clocks without unresolved conflict flags; otherwise it shows the earliest scheduled period. The local display updates every 30 seconds while visible, without network requests. A current lesson is a timetable projection, not evidence of physical attendance. Selected-date default and current-week buttons follow the Jakarta school date. The existing Dashboard detail cards, native/ITBA/MQ handling, education reminder, homeroom view, task links, admin edit controls and original feature directory remain available in teacher workspace.
- New responsive navy/orange cards, coverage bar, workflow shortcuts, and translations for new labels (ID/EN/AR). No new packages, tables, RPCs, triggers, storage, or Supabase polling. Existing HF11 snapshot, cache, refresh and route logic remain in place. The management overview avoids mounting the heavier teacher dashboard until selected. This is not a measured production performance gain.

## Verification (offline)

Exact package test script run using global TypeScript transpilation with Node test runner and an offline Supabase import stub that throws if actual createClient is invoked. Both baseline and candidate were tested with the same runner and working-directory layout.

- Alpha 01 baseline: 694 passed / 697 counted; Alpha 02: 703 passed / 706 counted. Nine new tests passed; same three baseline failures in both: domain-baseline test file (missing runtime dependency), RC3.4 dated-time source assertion, RC4.2 no-substitute/atomic mixed-write source assertion. These numbers are not a successful full npm test gate.
- Standalone domain semantic TypeScript check and changed TS/TSX transpilation/syntax checks performed. Full React typecheck and Vite build were blocked: npm offline cache lacked Supabase and npm registry lookup returned EAI_AGAIN. No browser runtime test of the integrated React app was possible; no live database accessed. No production performance benchmark.

## Installation / release gate

Use a new local folder or staging branch; preserve the previous Alpha 01. PERSONAL includes the exact original .env.local; SHAREABLE and PATCH omit it. Do not share PERSONAL or commit the environment file. Configure a staging database before testing any writes. No new SQL to install (existing HF11 migrations must already be installed for baseline functionality).

Run on Windows:

```powershell
npm.cmd install
npm.cmd run lint
npm.cmd test
npm.cmd run build
npm.cmd run dev
```

The inherited lockfile already omitted xlsx; use npm install rather than npm ci until locally reconciled. Verify guest dashboard, authorized staff dashboard and toggle, empty data, current vs selected date, combined classes and time overrides, Badal states (WAITING/ASSIGNED/NO_SUBSTITUTE), task queue, teacher selection, homeroom mode, mobile widths, Arabic display and all linked routes. Check that version-change banner/manual refresh still work. Compare network and console timings with Alpha 01; do not deploy production until these gates pass.

## Rollback

Use original Alpha 01 full source or restore its branch. No database rollback needed. Patch is root-relative and applies only to exact Alpha 01; no deletions are required. Existing old release documentation and migration files remain intact.
