# EX-RC.3.8.7.3 — Temporary Class without Homeroom
Baseline: EX-RC.3.8.7.2.

- Temporary classes show only JP 1–6 (normal clock follows day/gender, Friday has five teaching sessions under existing clock); custom count is 1–6 teaching periods, with no additional JP0.
- Sparse dates and slots permitted; only entered lessons are created. Team selection and latest effective availability including Badal, leave, real-time overlap, regular JP0 duty and save recheck remain intact.
- Migration replaces existing creation RPC and prevents new active temporary-class JP0 via dated writers; regular JP0 is unaffected. Existing JP0 records are NOT auto-deleted. Verifier lists current/future old rows. Existing historical records remain readable; new active JP0 writes, including restores of old JP0, are rejected. Use existing cancellation/clear functionality for old JP0 if needed.
- Dated import preview flags filled JP0 for temporary classes only; blank JP0 may clear an old assignment.

## Validation
- 35/35 targeted tests (including six new tests); Exam/EX plus effective schedule, Badal workload and consumer parity suite: see final run results.
- SQL verifier/smoke provided; SQL execution, full lint/build and browser UAT not verified locally. No live database mutations.

## Installation
1. Backup; apply migration 202612120003_v4_1_exrc3873_no_temporary_homeroom.sql after 202612120002_v4_1_exrc387_temporary_classes.sql in staging.
2. Run verifier; first result set all true; second result set lists pre-existing temporary JP0 (informational).
3. Run staging smoke with rollback; then deploy patch and run npm run lint, npm run build, npm run test:exam.
4. Check normal/custom creation, only populated sessions saved, availability dropdown and regular Homeroom unchanged.
