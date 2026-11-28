# E-JADWAL V3.20 RC1.7.1 HF7.6 — Workday Leave & WA Details

**Baseline:** RC1.7.1 HF7.5.1. **Release status:** staging candidate.

## Issue fixed

1. `TEACHING_PERIOD_HAS_NO_ACTIVE_TEACHING: JP 0` blocked leave submission even on a working day where regular KBM was cancelled (event / no teaching). The system confused attendance absence with substitute coverage.
2. WhatsApp permission request had only a generic greeting, forcing management to ask repeatedly what happened and for how long.

## Expected behavior

- **Workday with zero KBM:** the leave form may display only JP FREE. Submit is valid; FREE JPs record attendance but create **no coverage/badal**.
- **Mixed day:** active teaching JPs still create coverage; FREE JPs stay statistics-only.
- **JP0 homeroom:** only generates substitute coverage if homeroom duty is active and not suppressed by the academic calendar. A server-side discrepancy is normalized to FREE with an audit record rather than blocking the leave request.
- **Weekend and whole-school holiday:** frontend does not offer fallback FREE days. Supabase fallback is restricted to Mon–Fri, Friday to JP0–JP5, and excludes official calendar holidays with `libur/holiday/cuti bersama` labels.
- **WhatsApp:** the existing management chat now pre-fills `Rincian alasan` and `Rincian berapa lama akan izin`, using the entered reason/detail, date and selected JPs, with editable prompts for missing details.
- Existing screenshot evidence / management approval / staff-only direct submission rules remain unchanged.

## Technical changes

- Frontend derives FREE-only date ranges when all effective sessions are cancelled.
- SQL migration extends `ejadwal_school_period_active` to count eligible non-holiday school workdays even without active KBM and introduces `ejadwal_normalize_leave_workday_v320`. The public/staff v320 entrypoints normalize incorrectly marked TEACHING periods to FREE before invoking pre-existing audited RPCs; actual teaching still uses all original validators.
- The server returns `converted_free_periods`; the confirmation screen uses it to avoid offering upload for a JP converted to FREE.
- All converted JP are recorded in `audit_logs` (`LEAVE_TEACHING_TO_FREE_NORMALIZED`). No existing leave records are deleted or automatically rewritten.

## Installation (staging)

1. Backup the Supabase database.
2. Run `supabase/migrations/202611170001_v3_20_rc1_7_1_hf7_6_workday_free_leave.sql` in the staging SQL Editor. The migration is transactional (`BEGIN/COMMIT`).
3. Run `supabase/verifiers/202611170001_v3_20_rc1_7_1_hf7_6_workday_free_leave_readonly.sql` and verify function availability and date rules.
4. Apply PATCH HF7.5.1 → HF7.6 to the existing source, or use full PERSONAL/SHAREABLE HF7.6.
5. On Windows ARM64, in the project root:

```bat
npm.cmd run lint
npm.cmd test
npm.cmd run test:320
npm.cmd run build
```

If `node_modules` is missing, run `npm.cmd ci` before tests. Do not push a PERSONAL archive to GitHub, and never commit `.env.local`.

## UAT scenarios

1. Workday with class sessions cancelled by an event: a full-day request should contain FREE periods and submit successfully without coverage.
2. A genuine homeroom/teaching day: JP0/active teaching slots still need coverage.
3. Mixed teaching and FREE: only active TEACHING JP produces badal.
4. Staff direct approval for FREE-only requests: request APPROVED without WAITING badal records.
5. Ordinary teacher public request still requires management approval screenshot.
6. WhatsApp text includes concrete reason and duration; blanks remain editable.
7. A whole-school holiday should not be offered as a fallback working day.

## Verification done

- 7/7 HF7.6 functional/contract tests passed with TypeScript runtime transpilation.
- 3/3 HF7.3 free-period parity tests passed.
- 5/5 HF7.4 daily task recovery tests passed.
- Changed domain helpers passed isolated TypeScript check.
- PostgreSQL migration has **not** been executed against a live Supabase database in this environment.
- Full `tsc --noEmit`, whole-suite tests, and Vite build require project npm dependencies and are **not** yet verified here.

**Known design boundary:** the weekday workday fallback is a school-default rule for Mon–Fri. If a teacher's required attendance differs from the school calendar (e.g. compensatory off or Saturday duty), this is not automatically inferred. A later attendance-policy model may address exceptions explicitly, but this hotfix does not invent attendance data.
