# E-JADWAL V3.20 RC1.7.1 HF7.4 — Daily Task Password UX

**Baseline:** RC1.7.1 HF7.3 PERSONAL, exactly as supplied by the user. Staging candidate.

## What actually caused the friction
HF7.3 already stored **one password per leave request**, not per JP. But the teacher-facing **Lengkapi Tugas** page used a JP-by-JP selection workflow; after submitting one JP it cleared the active editor and gave the impression a new password was necessary. Its upload token also expired after **4 hours**.

## Fix
- Show missing assignments grouped by date; within a date, show all outstanding JPs.
- One **Buka Akses Tugas** unlock is reused while moving among JPs on the same date for the **same leave request**.
- After JP1 task is successfully saved, automatically select JP2 (or the next pending JP) **on that same date**, without resetting access.
- Preserve different tasks / resources per JP; do **not** copy one task into all JPs.
- Token expiry increased from 4 to **24 hours** in the existing server RPC. Existing passwords stay unchanged. Admin password changes still revoke previously issued tokens.
- The admin UI clarifies that a password applies to the JPs in its request.

## Important data-model boundary
Passwords and upload tokens are associated with **leave requests**, not with dates in the database. A teacher normally has one request for a date, so one password covers its JPs. If **multiple separate leave requests** exist for the same teacher/date, each still has its own password and request-scoped token; this hotfix deliberately does not merge distinct requests or retroactively rewrite existing passwords.

A 24-hour upload token is not the same as a unique password that changes every date. A multi-day leave request still has one request password; the UI groups tasks by selected date. For a *strict per-date credential across multiple requests*, the underlying request/task model would need a separate redesign.

## Files changed
- `src/components/LateTaskCompletion.tsx` — day-first UI and automatic next-JP flow
- `src/components/ApprovedLeaveMaintenanceAdmin.tsx` — clearer text
- `src/domain/taskRecovery.ts` — pure day grouping + next JP helper
- `src/__tests__/v3-20-rc1-7-1-hf7-4-daily-task-access.test.ts` — regressions
- `package.json` — add HF7.4 test to `test` and `test:320`
- `supabase/migrations/202611110004_v3_20_rc1_7_1_hf7_4_daily_task_access.sql` — update existing unlock RPC to 24 hours
- `supabase/verifiers/rc1_7_1_hf7_4_daily_task_readonly.sql` — read-only verification

## Staging setup
1. Backup current staging database and source.
2. Run `202611110004_v3_20_rc1_7_1_hf7_4_daily_task_access.sql` **once** in Supabase **staging** (only after HF7.3 migrations).
3. Run the read-only verifier; all fields should be `true`.
4. Install **FULL PERSONAL** or extract the patch onto a local HF7.3 source.
5. Run:

```bat
npm.cmd run lint
npm.cmd test
npm.cmd run test:320
npm.cmd run build
```

`npm.cmd ci` is only needed on an environment missing dependencies.

## UAT
- Teacher with a single approved request for one date and JP1 + JP2 pending: unlock once, submit JP1, verify JP2 opens immediately and no password is requested.
- JP1 and JP2 have different task text; compare both in the substitute/teaching team views after refresh.
- Switch to another date or another teacher: old date access is not silently reused.
- Change the request password in admin: existing token must no longer permit uploads.
- File/link upload works for the second JP using the same token.

## Validation boundary
This release has targeted source-level and Node type-strip tests. Browser UAT, full Vite/TypeScript build, and PostgreSQL transactions require local/staging verification when dependencies/database are available.
