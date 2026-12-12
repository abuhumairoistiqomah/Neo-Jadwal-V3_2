# NEO JADWAL V4.1 — EX-RC.3.6
## Published Period Editing & Dated Schedule Import
Status: staging candidate; not deployed. Baseline: user-supplied EX-RC.3.5.1 PERSONAL.

### 1. Published exam period
Staff can edit the title/start/end of a PUBLISHED period without converting to DRAFT. Confirmation explains the consequences. Excluded dates: active sessions, supervisor slots (including HR), controlling, exam Badal and exam-specific leave are soft archived with maintenance audit. Original dates within the new range remain; committee assignments and regular leave are unchanged. Expanding the period does not automatically restore archived assignments. FINALIZED protection and overlap/optimistic revision guards remain. No actual production dates were changed.

### 2. Data dan Impor → Impor Jadwal
Use Normal mode, ADMIN. XLSX/XLS workbook tab `ori` or clipboard TSV (select full weekday blocks including column A/B). Select the actual date for each weekday. The template uses weekday markers in B, classes C onward in next row, JP in A, time in B, cells `MAPEL (Guru 1 / Guru 2)`. Handles group-specific time labels and formula references supported by existing parser; XLSX formulas require cached results or supported simple references. Map unresolved teacher names to existing master IDs (not permanent aliases). Preview inferred combined groups, teacher teams and internal interval conflicts. Review before one atomic RPC. Existing recurring import remains unchanged.

Full-day replacement (default, explicit confirmation) replaces JP1–6 for each class/date with at least one imported lesson; blank slots become academic calendar cancellations, not dummy subjects. Uncheck to replace only populated slots. JP0 untouched unless explicitly imported. Existing imported cancellations in scope are inactivated, prior incidentals in scope archived, new overrides/additions inserted. No recurring master changes. Dates outside scope untouched. No new tables or dependencies. Existing room is inherited when available; no room data fabricated. Exam mode may still take precedence for dates within an active published exam. External conflicts, other calendar events, existing leave/Badal and rooms require operational review; no automatic reassignment or new business restriction is added. Identical subject/team/time is the existing combined-class inference heuristic; review before commit.

### 3. Installation sequence
1. Back up DB; verify baseline migrations through EX-RC.3.5.1 (including EX-RC.3.3.2 leave RPC).
2. In staging SQL Editor run `EX-RC.3.6-01-Migration.sql`, then read-only `EX-RC.3.6-02-Verifier.sql`; all true expected. Run `EX-RC.3.6-03-Staging-Smoke-Rollback.sql` only in staging. Its final rollback removes synthetic rows. Verify actual runtime, lock behavior, history, and performance. The migration itself changes function definitions, not operational data.
3. Install dependencies in your normal local environment (`npm ci`), run `npm run lint`, `npm run build`, `npm run test:exam`, then `npm run dev`. Run UAT below. Apply migration before deployment after staging acceptance. Do not execute smoke script in production.
4. In production only after acceptance: edit ASAS Ganjil 2026/2027 end to 2026-12-11 (start remains 2026-12-04); inspect archive confirmation before save. Download actual Google template as Excel. Import Monday 2026-12-14 and Tuesday 2026-12-15 using full-day replacement. Confirm preview. Reload and check regular mode, daily class and teacher schedules.

### 4. Offline evidence
V4 regression 344/344 (336 previous + 8 new), parser regression + new 16/16. Strict domain typecheck pass. Revisi 2 workbook matrix fixture: 496 assignments, 62 classes, 93 teachers, 90 combined groups, 126 Al-Qur'an assignments; no internal interval conflicts or Monday JP3 Ade assignment. Fixture reconstructed from source XLSX, master identities mocked from names; not live database or exact live worksheet comparison. PostgreSQL runtime and browser UAT not executed here. Full project typecheck/build not verified because dependencies unavailable. No actual production writes.

### 5. UAT release gates
- [ ] Migration and verifier pass; staging smoke rollback pass.
- [ ] Edit PUBLISHED period 04–18 Dec to 04–11 Dec; status unchanged.
- [ ] Existing exam data up to 11 Dec remains; excluded dates archived and audit readable.
- [ ] Excluded exam Badal/leave/controlling and homeroom sessions not active; regular leave/committee untouched.
- [ ] FINALIZED editing blocked; stale revision and overlaps rejected.
- [ ] Extend dates without resurrecting archived records; reimport published dates works.
- [ ] Normal mode appears automatically on 14 Dec; manually check academic calendar events.
- [ ] New menu opens as ADMIN; existing master importer works; non-admin cannot publish.
- [ ] XLSX ori and clipboard TSV; dates map correctly; unselected weekday not changed.
- [ ] Preview 496 slots, 62 classes, 90 combined sessions, 126 Qur'an slots; verify 94 two-teacher slots.
- [ ] JP2 gender times; Ade Monday JP3 free; teacher mappings correct.
- [ ] No teacher overlap inside import; inspect conflicts outside scope, physical rooms, current leave/Badal.
- [ ] Full-day option: JP5/6 non-KBM for imported classes; JP0 remains; merge option retains other slots.
- [ ] Reimport same scope: one effective slot per date/class/JP; history remains; invalid batch rolls back.
- [ ] Teacher/Class/Room schedules, guest/staff, attendance/analytics and availability reflect dates correctly.
- [ ] Master schedule and dates outside scope unchanged; audit/version history visible.
- [ ] Full TypeScript project check, Vite production build and mobile browser checks.
