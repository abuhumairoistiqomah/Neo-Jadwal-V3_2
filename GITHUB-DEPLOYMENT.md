# NEO JADWAL V4.1 — EX-RC.3.8.11 (GitHub package)

Status: STAGING CANDIDATE — production HOLD. Use a private repository: legacy source and test fixtures contain internal school references and potentially personal data. Do not publish this repository publicly without a separate privacy review.

## Upload

Extract the ZIP and commit its contents (package.json, src/, supabase/, etc.) to a staging branch of the existing repository. Do not commit the ZIP itself as a replacement for source code. If using GitHub's browser uploader, include hidden files such as .gitignore and .env.example; Git or GitHub Desktop is preferable for a repository of this size.

## Environment

Copy .env.example to .env.local for local use and supply your own staging configuration. For a Vercel preview deployment, set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY in project environment variables for Preview (and separately for Production after approval). Use only browser-safe Supabase publishable/anon values, never a service-role or secret key. Never commit .env.local or real API keys.

## Build and release

- Install: npm ci
- Validate: npm run lint, npm run build, npm run test:health, npm run test:leave-parity, npm run test:exam, npm test
- Build output: dist (Vite)
- Follow EX-RC.3.8.11-Release-Notes.md for staging SQL preflight, migration, verifier, smoke and UAT.

This archive is a repackaging of the previous candidate, not a new application release. Build and live SQL/RLS verification remain pending.
