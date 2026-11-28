# E-JADWAL V3.20 RC1.7.1 HF7.5.1 — LateTaskCompletion TypeScript Hotfix

## Baseline
RC1.7.1 HF7.5. This hotfix contains **no functional changes to scheduling, Supabase data, or password behavior**.

## Root cause
`LateTaskCompletion.tsx` grouped `MissingTaskSession` rows through the generic `groupPendingTasksByDay` helper, but the resulting `day.sessions` values were seen by TypeScript as the minimal `DatedPendingTask` type. Fields used by the view (`kelas`, `mapel`, `guru_pengganti`, etc.) were therefore reported missing. This caused seven TypeScript errors (TS2345 and TS2339).

## Changes
1. `src/components/LateTaskCompletion.tsx`: preserve the full session type explicitly with `groupPendingTasksByDay<MissingTaskSession>(visibleSessions)`.
2. `src/__tests__/v3-20-rc1-7-1-hf7-4-daily-task-access.test.ts`: update the static contract check and add a regression test asserting that classes, subjects and substitute names survive grouping.

No SQL migration required. Existing task access tokens and the one-password-per-application/day interface are unaffected.

## Install
If using HF7.5, extract the HF7.5.1 patch into the project root containing `package.json` and overwrite the two files. **Do not extract over a different baseline version.** Full Source PERSONAL and SHAREABLE packages are also provided. PERSONAL retains `.env.local` from HF7.5; do not share this archive.

Run on the Windows Snapdragon laptop:

```bat
npm.cmd run lint
npm.cmd test
npm.cmd run test:320
npm.cmd run build
```

If dependencies were not installed, first run `npm.cmd ci`.

## Verification
- HF7.4/HF7.5.1 task access focus suite: **5/5 passed** using Node's TypeScript stripping.
- `src/domain/taskRecovery.ts`: isolated TypeScript typecheck passed.
- Both modified TS/TSX files: TypeScript parse diagnostics 0.
- Full `npm ci`, `tsc --noEmit`, all tests, and build **not verified** in authoring environment: npm registry DNS returned `EAI_AGAIN`.
- This is a **staging candidate** until local lint/test/build and browser UAT pass.

## UAT
Open **Lengkapi Tugas** for a teacher with at least two uncompleted JP in one izin day. Verify that JP rows display `mapel`, `kelas`, `guru_pengganti`, contact actions, and that completing JP1 automatically proceeds to JP2 without requesting the password again.
