# E-Jadwal V3.20 RC1.7.1 HF7.3 — JP FREE / Teaching-Team SQL Parity

## Report
In **Ajukan Izin**, Yusril's JP3 showed **JAM KOSONG / JP FREE** while submission failed with `FREE_PERIOD_HAS_TEACHING: JP 3`.

## Root cause found in source (candidate for this specific incident)
The frontend treats an incidental with *any* teacher overrides as a **complete teaching-team replacement** (`replaceTeachers: true`), clearing all unused team positions. The existing SQL validator inherited master teachers for positions that the dated override did not explicitly touch. Thus it could mark a displaced master teacher as teaching while the browser showed JP FREE. This is a verified code-level mismatch; the exact Yusril record needs live Supabase verification.

## Fix
- `ejadwal_teacher_scheduled_for_leave_slot(uuid,date,uuid,smallint)` now treats any dated teacher-team override as a full team replacement: only explicit `SET` positions count, empty/CLEAR positions do not inherit old masters.
- A date-specific room/subject/time override with no teacher-team overrides still inherits master teachers.
- A teacher who is truly still assigned to an effective class is still blocked from being entered as JP FREE.
- Multi-class virtual Homeroom/JP0 logic from RC3.4.5 remains intact.
- No changes to the visual timetable, coverage creation, leave statistics, teacher contact, or public task access.

## Critical verification
1. Back up Supabase **staging**.
2. Run the **READ-ONLY verifier BEFORE migration**, adjusting date if necessary. If a row says `master_contains_teacher = true`, `has_dated_team_override = true`, `dated_override_contains_teacher = false`, and `current_validator_says_teaching = true`, this confirms the precise mismatch for that class.
3. Run migration `202611110003_v3_20_rc1_7_1_hf7_3_free_period_team_override_parity.sql` in staging.
4. Run the verifier again. `current_validator_says_teaching` should match `expected_effective_teacher` for team-override cases. Re-submit a dummy leave; make sure actual teaching slots are still rejected if misclassified as FREE.
5. Run `npm.cmd run lint`, `npm.cmd test`, `npm.cmd run test:320`, and `npm.cmd run build` on a Windows ARM64 development machine.

**No live PostgreSQL or full project lint/build was available in this environment; this is a staging candidate.** If the verifier indicates JP3 truly has effective teaching, do not bypass validation: inspect that class's master, incidental and calendar setup instead.

## Packaging
- PERSONAL: preserves `.env.local` from HF7.2. **Never share this archive.**
- SHAREABLE: no `.env.local`.
- PATCH: relative to HF7.2, includes migration/verifier/test/package.json/release notes only.
