# NEO JADWAL V4.1 — EX05.1
Baseline: EX05. UAT EX05: 37/37 reported by user.

## Changes
- Recap: synchronized top and bottom horizontal scrolling, sticky column header and teacher name, bounded-height desktop table. Below the lg breakpoint, teacher cards display all metrics without horizontal scrolling. CSV and filters preserved; separate controlling count/minutes added.
- Panitia Ujian: event-scoped roster independent from login roles; teacher, duty, standby urgency. Admin/Wakasek only, draft or published; finalized read-only. Edit and archive, audit, optimistic event revision. IMPORTANT blocks Badal on server and frontend; NORMAL is selectable with warning triangle and lower priority; FLEXIBLE obeys ordinary availability. Cannot mark IMPORTANT if an active Badal exists today or later without resolving it first. Historic Badal is retained.
- Controlling: separate session-based duties, teacher + area, manual add/edit/archive for published event. A controlling assignment blocks exam Badal for that session and guards assignment changes in both directions. The same area may have multiple controllers. No synthetic student class. Personal/management schedule shows controlling; classroom/room views remain actual exams. Recap controls are separate from invigilation counts. Approved leave makes controlling ineffective; admin manually resolves it. No automatic controlling Badal.
- Existing matrix and importer unchanged. Planned EX05.2: reserved columns e.g. CONTROLLING 1 (LANTAI 1), cell CONTROLLING (GURU ALIAS); parse and atomically persist separate duties on draft import and validate cross-duty clashes before publication. Do not use this syntax in EX05.1 yet.
- EX06 account role remains pending. Membership is not an authorization grant. Regular cross-context conflicts still require review. No new startup polling.

## Installation
Backup/staging first. Apply EX05.1 migration after EX05, then read-only verifier. Deploy matching frontend. Rollback only if neither new table contains history; restore EX05 source together. Do not run rollback in normal installation.

## Checks performed
143/143 targeted V4 node tests with local TypeScript loader, including 10 new tests; strict TypeScript domain checks passed. Full project typecheck attempted: missing React and other npm packages; no additional non-dependency diagnostic counts vs baseline before final recap additions. No PostgreSQL runtime, actual RLS, browser sticky/scroll, full npm regression or production Vite build verified here. Source contracts are not integration tests. No production database changes.
