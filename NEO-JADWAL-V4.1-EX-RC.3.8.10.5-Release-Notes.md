# EX-RC.3.8.10.5 — Timetable Cutoff Fix & Auto WhatsApp Leave Submission

Baseline: EX-RC.3.8.10.4. No production changes performed.

## Changes
- Parent schedule model clamps grade 1–2 regular class rows to 14:20 (Mon–Thu) and 10:20 (Fri) before deduplication and PDF row-key generation. All programs/genders; temporary classes and upper grades unaffected. No synthetic row beyond cutoff, no change to stored schedule or attendance. Shared parent PDF, PNG, HTML and BC model.
- Public normal leave form replaces proof-first screenshot workflow and separate management WA link with submit → SUBMITTED receipt → existing task upload workflow → same-tab WhatsApp handoff. Message uses existing management number and template, plus teacher name and request code. Retry link only after success; user still presses Send. Existing staff direct submission/approval stays unchanged. Existing evidence RPCs, bucket and approval guard remain. Old PENDING_EVIDENCE drafts are not migrated.
- New SQL entrypoint validates category, reuses canonical workday normalization and v3 submission core, creates SUBMITTED only, audit logs WA handoff intent, and serializes new public requests by teacher/date. No approval bypass or automatic badal. Historical UI tests requiring screenshot-first behavior explicitly updated to the new approved business rule.
- Review queue copy now asks staff to confirm with management if digital evidence is absent; no approval workflow change.

## Deployment
1. Back up and run 01 migration in staging; then 02 verifier (all true) and 03 smoke (rollback). Smoke chooses an available FREE JP from staging; it raises a clear error if no fixture exists. Never run smoke in production. Staging execution was not performed here.
2. Apply migration to production after staging passes. Deploy frontend patch over 3.8.10.4. No new npm dependencies.
3. npm run lint; npm run build; npm run test:cutoff-leave-wa; npm run test:exam; npm run dev.
4. UAT: grade 1/2 INTER/MQ both genders, verify one JP6 ending 14:20, Friday 10:20; grade 3+ and temporary unaffected; public full/partial day permission, failed RPC does not open WA, success enters review queue and WA prefilled; task uploads, staff approval, no duplicate submissions, old evidence still accessible.

## Validation in this environment
- 498/498 Exam/EX tests, including 6 new tests, through global ts-node offline transpile-only runner.
- 68 leave/approval and historical tests passed; one additional suite (scoped reads) could not load because @supabase/supabase-js is absent.
- Strict domain TypeScript check passed (parentScheduleExport / parentSchedulePdf); 5 TS/TSX syntax checks passed.
- npm ci --offline fails ENOTCACHED for @supabase/supabase-js. Full lint/build, actual Supabase migration/smoke, browser navigation and WhatsApp mobile UAT not verified.
- WhatsApp handoff opens prefilled conversation, not automatic sending. The public RPC accepts submissions without screenshot as requested, but status remains SUBMITTED until authorized staff decides. Audit records submission, not proof of WA delivery. Duplicate locking is scoped to the new public RPC; older paths retain their existing checks.
