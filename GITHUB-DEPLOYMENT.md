# NEO JADWAL V4.1 — EX-RC.3.8.11.1 (GitHub package)
Status: STAGING CANDIDATE — production HOLD pending Supabase staging/UAT.

1. Extract ZIP, commit contents (package.json, src/, supabase/, etc.) to your **private** staging branch, not the ZIP itself. Include .gitignore and .env.example. Source and historical fixtures contain internal school references, so do not publish to a public repository without a privacy review.
2. Apply migration `supabase/migrations/202612220001_v4_1_exrc38111_attendance_leave.sql` once, **after** EX-RC.3.8.11's 202612160001. Use preflight, verifier and staging rollback smoke from supabase/verifiers per release notes.
3. Local: copy .env.example to .env.local and populate your staging configuration. For Vercel Preview, configure VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY as environment variables. Never commit .env.local, service-role or secret keys.
4. Build:
   * npm ci
   * npm run lint
   * npm run build
   * npm run test:attendance
   * node --import tsx --test src/__tests__/*.test.ts (full regression)
5. Build output: dist (Vite). Preview and complete UAT before enabling production. Eight baseline test failures remain, and production Supabase has not been validated by this package.
See EX-RC.3.8.11.1-Release-Notes.md for detailed scope, deployment and recovery.
