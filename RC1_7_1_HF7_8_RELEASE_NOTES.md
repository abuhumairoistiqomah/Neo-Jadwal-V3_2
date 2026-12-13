# E-JADWAL V3.20 RC1.7.1 HF7.8 — Badal workload: unique instructional JP

Baseline: HF7.7. Frontend-only release. No SQL, schema, RPC, RLS, or Supabase request changes.

## Policy
- Input Inval / Badal: count unique `date|period` slots per teacher, JP 1–6 only. Homeroom/JP-0 is excluded from current daily and weekly teaching workload, form projections and workload ranking. A row explicitly labelled Homeroom is excluded even if its period is incorrectly a teaching number.
- Management Analytics (including HF7.7 non-school-duty metric), attendance, leave submission, approval and Homeroom replacement/coverage remain unchanged. JP-0 is still a school duty.
- Scheduled teaching and companion assignments retain their existing workload meaning in Badal. Companion availability and target-class policies are not changed.

## Changes
- Build the workload from the canonical dated effective schedule (master + incidentals + applicable leave/badal + calendar). Group by teacher and date/JP, not class, including combined classes and team-teaching.
- `base - calendar - leave + incremental badal = effective unique slots`. Calendar subtraction is only when all scheduled rows in the slot are suppressed; leave subtraction is only when an active scheduled slot has no remaining regular assignment. Badal is the number of active substitute slots not already in the remaining regular set. Unmatched historic logs or cancelled lessons do not add teaching workload.
- Projections union existing effective slots and draft form assignment slots. An overlap does not increase the count; existing availability checks and warnings are preserved. Selected candidate summary no longer labels a blocked/busy candidate Available. No new hard-block policy is introduced.
- Weekly headline shows effective workload consistently; breakdown includes calendar deduction. Existing Management Analytics files and migrations unchanged byte-for-byte.

## Changed files
- `src/domain/inval/badalWorkload.ts`
- `src/components/InputGuruPengganti.tsx`
- `src/__tests__/v3-20-rc1-7-1-hf7-8-badal-workload.test.ts`
- `package.json` (add new regression suite to test commands only)
- this release note

## Verification
35 tests passed (6 new workload cases, existing canonical effective schedule, recommendation index and management-category regression tests) using installed TypeScript transpilation to an isolated Node test tree. Modified TS/TSX syntax check passed. Full application typecheck/build/browser integration were not run here: project dependencies are not installed. Run `npm ci`, `npm run lint`, `npm test`, `npm run build` and verify on the intended deployment environment. Validate actual school data for a combined class, saved badal overlap and JP-0 before deploying. Production was not changed.

Apply PATCH over HF7.7 or use the corresponding full source. PERSONAL preserves the original `.env.local`; SHAREABLE and PATCH omit it. Rebuild/redeploy frontend only.
