# EX-RC.3.8.10.7 — Leave Free-Period Parity Hotfix
Baseline: EX-RC.3.8.10.6 PERSONAL (PDF and broadcast preserved).

## Incident
Staff submission screenshot shows JP 3 JAM KOSONG, then `FREE_PERIOD_HAS_TEACHING: JP 3` (Khoiruddin Akmal). Existing HF7.3 source already implements full dated team replacement; exact installed function/data cannot be confirmed without a live SQL verifier. This release reasserts that rule and removes independent calendar classification from the period/core validators. It does not blindly force JP3 to FREE.

## Changes
- `ejadwal_teacher_scheduled_for_leave_slot`: active class/date, complete dated teacher replacement, CLEAR, room/subject inheritance, regular legacy master rows, JP0 and calendar; explicit dated teaching can override nonholiday activity, never holiday or technical import-empty marker. When multiple active dated rows exist, retain existing SQL latest updated_at, id precedence. Overlapping holidays/technical empty markers take precedence conservatively.
- `ejadwal_teacher_has_active_teaching_at_period`: uses the same per-class resolver. Legacy base submit retains validation and privileges, reuses resolver instead of separate calendar veto; if duplicate master rows exist without dated override it prefers matching teacher for stored provenance.
- New read-only RPC `ejadwal_leave_day_assignments_v1`: selected teacher/date, class/subject/source only, no private leave data or write privileges. Form compares existing local period rows against server assignments before displaying/allowing submit. Retains original period universe and existing leave exclusions; matching rows preserve grouping and times. Changed assignments show actual server classes, preserve local period times, do not infer a new combined group. Existing changed-JP task/selection clearing stays in place. If server verification fails, form cannot submit until refresh; migration must be applied before frontend.
- If a FREE submission is rejected after the server schedule changed, UI retrieves class/subject/source detail and asks for refresh. No auto-retry or fictional Badal.
- Explicit CLEAR mapping now safely uses existing full-replacement flag rather than throwing. This mapper is shared with other timetable surfaces; no business rule change to CLEAR.
- Existing staff/guest roles, approval workflow, WhatsApp redirection, task handling, PDF, BC and exam mode unchanged. No new packages or data rewrite. SQL still rejects real teaching submitted as FREE. FREE creates no teaching coverage. No automatic approval introduced.

## Deploy and verify
1. Back up staging. Run `02-Verifier` before migration; it reports JP3 on Dec 14 and 15 for screenshot teacher and the installed helper. If no target found, adjust teacher name/date. Capture results.
2. Apply `01-Migration` in staging, then run verifier again. New projection must exist; raw validators/submit stay private. A genuine effective teaching assignment must remain true. If discrepancy persists, inspect trace rows rather than bypassing validation.
3. Run `03-Staging-Smoke-Rollback` as staging DB owner only. Creates isolated synthetic data and exercises public shared submit core, then rolls back. Staff authenticated submission and immediate approval require actual UAT; no staff impersonation in smoke.
4. Extract PATCH relative to 3.8.10.6, or use full source. Run npm run lint, npm run build, npm run test:leave-parity, npm run test:exam, npm run dev. Apply migration before deploying frontend to production, only after staging passes.
5. UAT: screenshot teacher/date, select JP3 and genuine teaching JP(s), submit as staff SUBMITTED. Verify recorded FREE has no coverage or task, TEACHING slots/tasks retained; then approve and verify only genuine teaching enters Badal. Repeat guest path; check old requests and PDF/BC. If preflight shows actual teaching at JP3, inspect its class; do not override it as FREE.

## Validation and limitations
Offline focused tests 61/61 PASS (11 new tests including source contracts), strict parity-domain typecheck PASS and syntax transpilation 6/6 PASS. Full Exam/EX regression: see final delivery results. No PostgreSQL service or project npm dependencies in this environment; migration and smoke are not executed, full project lint/build and physical browser/real Supabase UAT not verified. Exact live JP3 cause is not confirmed. Deploy to staging first.
