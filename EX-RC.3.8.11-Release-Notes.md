# NEO JADWAL V4.1 — EX-RC.3.8.11
## Intelligent Leave, Health Intelligence & Operational Awareness
**STAGING CANDIDATE — NOT APPROVED FOR PRODUCTION**
Baseline: EX-RC.3.8.10.7 (original archive unchanged). Policy H-01–H-45 approved; implementation and validation are distinct.

### Candidate implementation
- Regular/exam request: SICK/NON_SICK, mandatory private notes, short public reason, optional regular tasks, existing absence category retained. Sick request opens a 17-question wizard; conditional validation in client and SQL; narrative generation without AI; WhatsApp after successful submission.
- Staff bypass: role-checked SQL, direct approval, missing answers represented by empty JSON, bypass provenance, template copy. Medical documentation and leave approval are independent. Existing approval engines are reused.
- Rekam Medis: private paginated list (25), date/status/name filters, lazy detail, all questions editable, partial/complete states, audit, optimistic concurrency. Exam identity/date edits do not transfer prior health records to a different teacher/date.
- Daily approved leave: collapsed dropdown, 07:00 WIB popup, authenticated daily receipt, guest browser-local receipt, polling and focus refresh; no health answers in public projection.
- Sick reminder: prior approved classified sick leave on preceding effective school day; school calendar and published exam sessions checked. No automatic rejection or upload requirement. Legacy sick reasons are not inferred.
- Separate private tables, role-guarded RPCs, direct legacy submission routes revoked, existing pending evidence finalization retained. No destructive migration. No changes to PDF/Broadcast generator.

### Actual QA in this environment
Tests executed through a local TypeScript transpilation loader, not normal npm/tsx or browser tests. Baseline broad run: 1,226 total / 1,212 pass / 14 fail. Candidate broad run before final three contract-assertion updates: 1,243 total / 1,226 pass / 17 fail. Four earlier focused outdated API assertions were already adjusted, focused run 47/47. Three remaining newly failing assertions were adjusted to the new wrapper while retaining checks of the old core; affected test files rerun 17/17. New health suite 17/17. Full suite not rerun after final three updates; do not infer all tests pass. 19 changed TS files transpile with zero syntax diagnostics; this is not type checking. See QA logs. Baseline failures include missing npm dependencies and existing source-text assertions. No live database, authenticated role tests, full typecheck/build, browser/mobile or WhatsApp device tests. npm ci failed offline (ENOTCACHED) and online (EAI_AGAIN).

### Known gaps / decisions requiring staging review
- H-21 deeper Teacher Health Intelligence deferred as approved. Current release adds data foundation, not analytics dashboard.
- H-23/H-25 reminder is a boolean based on previous effective school day, not an exact teacher-specific streak count; legacy unknown and complex multi-date histories are not inferred. Verify weekend, holiday, exam, individual workday and date-boundary scenarios. Management indicator is available in detail; full streak count not implemented.
- Preview includes narrative and request context but is not guaranteed byte-identical to final WhatsApp message; receipt ID is assigned after commit. New UI strings largely Indonesian; full EN/AR localization incomplete. Verify exact rubrics, template wording, and narrative on device.
- Guest operational list follows existing public dashboard convention. The public reminder accepts roster name and date and returns only a boolean, but this still reveals a limited prior sick-leave fact to a caller. Confirm school privacy policy before enabling. If guest should not access this, change design/authentication before deployment. No diagnosis, notes, address, or health answers in new public list; historical/non-sick short reasons are user-entered and may themselves contain sensitive details. Review existing public projections as well.
- Health record protection is static design only until RLS/ACL and RPC tests pass on staging. Confirm staff role mapping (ADMIN/WAKASEK). Validate transactional approval/Badal, existing maintenance and evidence workflow, concurrent calls, and all legacy RPC grants. Confirm direct table INSERT revocation doesn't break other admin workflows. The migration changes RPC access; old cached frontend submissions may fail until refreshed. Coordinate deployment. The schema retains health records if leave is soft-deleted; foreign key RESTRICT can prevent hard deletion. Establish privacy/retention policy and restricted audit access; WhatsApp sends sensitive information to designated management only.
- No production rollback script that deletes records. Before migration snapshot schema, ACLs and data; if rollback required coordinate source and RPC ACL restore with DBA, retain health/audit records. Smoke rollback only rolls back its own staging transaction.

### Staging procedure (do not run on production yet)
1. Extract full source to a new directory OR overlay patch on a clean 3.8.10.7 copy. Keep original baseline. Copy your own `.env.local` locally, using **staging** credentials. No .env.local in the delivered ZIPs.
2. `npm ci`, `npm run lint`, `npm run build`, `npm run test:health`, `npm run test:leave-parity`, `npm run test:exam`, `npm test`. Resolve all new build/test errors. Compare known baseline failures; do not waive security or runtime failures.
3. Run SQL preflight on staging; every `present` must be true. Confirm all prior migrations installed. Take backup. Run migration, then verifier (all boolean checks true), then smoke rollback. Do not run smoke if role/JWT context is not a clean SQL editor staging session.
4. Run UAT below with synthetic teacher/accounts. Validate both authenticated and guest roles. No real health data during QA.
5. Only after successful staging and explicit PO approval, coordinate production migration/frontend deployment and refresh clients. No production change was made here.

### UAT gates (all pending actual environment)
- Normal non-sick, blank reason/notes rejected, tasks optional; old categories and historical approvals intact.
- Sick wizard all 17 questions, other fields, medical date/facility, back/forward, empty answers rejected in RPC, cancel without active record, one submit and WhatsApp only after success; compare preview and final text.
- Regular/exam, JP FREE / JP0 / merged / teaching; previous approved vs rejected/pending; weekend/holiday reminders; no hard doctor requirement; verify previous hotfix specifically.
- Admin complete and bypass paths; anonymous/nonstaff bypass rejected even direct RPC; approval and Badal exactly once, no duplicate tasks, no unauthorized approve. Legacy pending evidence finalization.
- Rekam Medis lightweight list payload, paging/filter, detail fetch only one ID, edit all fields partial/complete, provenance and audit; concurrent edit conflict; editing does not change leave/Badal; archive/edit identity cases.
- Guest and nonstaff direct sensitive table/RPC denial; no notes or answers in dashboard/broadcast/public responses; check old APIs cannot bypass new validations; review public reminder and free-text reasons.
- 06:59 vs 07:00 WIB, first open, focus, no approved leave, late approval, refresh, cross-device authenticated, guest local storage, day rollover; no repeated popup after claim; list updates on later approval.
- Mobile Android/iOS, desktop, WhatsApp template copy, long narrative, no external AI, existing PDF/BC, language labels, performance queries and build.
