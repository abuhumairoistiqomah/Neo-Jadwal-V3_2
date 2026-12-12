# EX-RC.3.8.7.2 — Temporary Class Teacher Availability
Baseline: EX-RC.3.8.7.1 (TypeScript hotfix retained).

## Changes
- Temporary class teacher picker now resolves the effective dated schedule instead of displaying a name-only master list. Each candidate shows occupied classes, subject, JP, actual clock and teaching/Badal/incidental status, or leave/availability restriction. Free candidates first, gender and shared Badal daily/weekly workload as secondary ranking. Same-team duplicates remain filtered.
- Actual interval intersection is used for dated sessions (including JP0 and other temporary classes); if a stored clock is invalid the existing JP fallback applies. Approved leave on FREE periods and substitute constraints use the normal period clock (gender-aware, general Friday clock). Inactive master teachers excluded. Calendar-suppressed lessons do not create occupied time.
- Loads one snapshot per selected date/form refresh, approved leave and active substitute constraints; refresh button included. While loading or failed, picker and save unavailable, no misleading free status. Existing entries retained across date changes and refreshes. On save, reload all active dates with version check and existing explicit admin confirmation on warnings. Room warnings remain. No new hard business-rule prohibition on assigning a busy/leave/restricted teacher; existing confirmation policy retained. No swap automation.
- Workload shown is saved effective workload, not draft projection. Uses existing unique teacher/date/JP Badal workload, JP0 excluded. For custom time, occupied status is interval-based, not period-based workload.
- No SQL changes, no production mutation. Existing 3.8.7 migration required. Browser / live Supabase readbacks not verified. Full lint/build unavailable offline because React/Supabase dependencies not installed; strict domain typecheck and syntax checks passed. Read freshness only at form open, date change, manual refresh, save; no continuous monitoring. Version check is not a guarantee against all concurrent writes. Approved leave and constraints are advisory in this editor. No changes to ordinary Badal or other screens.

## Validation
- 13 new tests; combined regression 445/445 (Exam/EX, effective schedule, Badal workload, substitute availability) via offline ts-node ESM loader.
- Strict TypeScript check of new domain module passed; 4 new/changed source/test files syntax transpilation passed.

## Install
Extract PATCH into 3.8.7.1 project, replace files. Existing SQL unchanged. Run npm run lint, npm run build, npm run test:exam and npm run dev. Test a teacher assigned to a regular lesson, Badal and approved FREE leave, another temporary class, custom overlap with adjacent JP, selected-date change and manual refresh; then verify save warning for a new conflict. Do not deploy until live tests pass.
