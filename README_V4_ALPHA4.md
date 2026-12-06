# NEO JADWAL V4 — Alpha 04: Operational Experience

Baseline: Alpha 03 PERSONAL, user UAT 16/16 PASS. This release adds a daily Dashboard notice preference and focused operational UI modernization. No new database migrations, dependencies, RPCs or polling requests. Existing scheduling algorithms, authorization and persistence remain unchanged.

## Daily calendar notice
- Only the existing green **Informasi Kalender Akademik** banner in Teacher Dashboard (including wali kelas) changes. The separate **Agenda 14 Hari Mendatang** retains its previous default-collapsed policy. The banner is still rendered only if the selected schedule date has academic calendar events. The preference is independent of the selected schedule date; it does not advance that date at midnight.
- Default open; Sembunyikan stores the current Jakarta calendar date under `neo_jadwal_calendar_notice_hidden_school_date_v1` in localStorage. Tampilkan Detail clears it. Same-day refresh, navigation and normal browser reopen keep the banner closed. All users of the same browser profile/origin share this non-sensitive presentation preference. A different device/browser is independent. No persistent data is changed on Supabase.
- A one-shot browser timeout targets next midnight Jakarta; focus/visibility recovery checks the clock and storage events synchronize same-origin tabs. Browser suspension can delay the timeout until resume. If storage is blocked, memory fallback covers remounts in the running session but not a full reload. If there is no agenda on the selected date, the banner remains absent as before.

## Operational UI
- Input Badal: three-stage visual guide, progress based on operator sessions with a replacement selection, not confirmed validation or saved records; group sessions remain single operator entries. Existing recommendations, conflict and approved-period checks, submit handlers and relocation controls retained.
- Leave Approval: staff-only count shortcuts scroll to the existing pending approval and waiting list sections. Both lists remain visible; no form reset or new query. Loading/error counts use a dash and don't claim an empty queue on failed reads. Prior loaded rows can remain visible after a failed refresh; error is shown. Existing authority and action handlers remain.
- Leave Request: numbered section headers and compact mobile padding, preserving scoped schedule fetch, proof upload, period/task requirements and submission logic.
- Late Task Completion, Badal Log, Approved Leave Maintenance and Action Center: scoped styling, compact layout, keyboard-focusable log table. Action Center hides remote-dependent counts/combined totals while reading or failing; locally derived missing tasks and conflicts remain visible. Existing polling cadence and write handlers retained. No new write logic. New labels translated ID/EN/AR; existing legacy labels are not comprehensively retranslated.
- Not included: redesign of all administrative editors, new queue filters or workflow changes, analytics redesign (Alpha 05), new database reads. The operational work is deliberately conservative.

## Validation
114/114 targeted offline tests pass (8 new tests: pure date/storage tests and source contracts). Includes regression suites for leave, approvals, Badal, official duty, grouping, task access, calendar reminder, V4 Alpha 02/03, and trilingual. Tests use global TypeScript transpilation and Node test runner. 12 changed TS/TSX files have no transpile syntax errors. Strict isolated typecheck of the new pure date/storage helper passed. Existing domain files, App routing, infrastructure, SQL, and .env.local are byte-identical to Alpha03. No full npm regression suite, full TypeScript typecheck, Vite production build, actual React browser test, production performance measurement or live Supabase validation in this environment (dependencies absent). No database access or writes. Source-level checks do not prove runtime layout, storage events or midnight scheduling; UAT is required.

## Install
Use a new branch/folder; overlay PATCH on Alpha03 or extract full source. PERSONAL retains original .env.local; do not share or commit it. SHAREABLE and PATCH exclude it. No SQL needed. Run npm.cmd install, npm.cmd run lint, npm.cmd test, npm.cmd run build, npm.cmd run dev. Use staging for write operations.

## UAT
- Banner default open with a date containing agenda; hide, refresh, change page/teacher, return, close/reopen browser on same day; reopen manually. Midnight WIB or controlled clock simulation and resume from background; same-origin second tab. Separate 14-day reminder unchanged. If using clock simulation, do it in an isolated browser/test environment, not the live operational workflow.
- Badal regular, approved waiting and official duty, grouped sessions, selection progress, verification, conflict/constraint validation, save and room relocation.
- Leave approval staff role, shortcut navigation, approve/reject, waiting list handoff, loading/error display; guest permissions unchanged.
- Leave request with teaching/FREE and mandatory evidence; late-task completion and daily password; approved leave correction; Badal log and WhatsApp; Action Center counts and navigation; mobile and ID/EN/AR. Dashboard and HF11 regression.

Rollback: restore Alpha03 source; no database rollback required. The unused date-only localStorage preference may remain safely in the browser.
