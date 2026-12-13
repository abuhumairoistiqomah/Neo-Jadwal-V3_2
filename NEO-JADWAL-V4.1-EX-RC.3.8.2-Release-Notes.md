# NEO JADWAL V4.1 — EX-RC.3.8.2
## Sort Header Type Compatibility Hotfix
Baseline: EX-RC.3.8.1. Frontend-only.

Both TabelJamKosong.tsx and WeeklyEffectiveEditor.tsx pass numeric React keys to FreePeriodSortHeader. The project does not explicitly declare @types/react or @types/react-dom. Where JSX IntrinsicAttributes is unavailable, TypeScript checks key against the declared component props and emits TS2322. Add optional key?: string | number to the shared header prop type for compatibility; React still consumes the key, and the component does not read or forward it. No changes to the two callers, rendering, sort logic, or weekly editor logic. Package versions updated for traceability; no dependencies added.

## Validation
- Strict isolated JSX typecheck with minimal ambient declarations deliberately lacking IntrinsicAttributes: baseline reproduced two TS2322 errors; patched header passes with zero errors. Fixture models both reported call sites; it is not a full project typecheck.
- Exam/EX regression: 342/342 pass using offline CommonJS transpile hook and patched source directory for source assertions.
- Full npm run lint, Vite build and browser UAT not verified here because project dependencies are not installed.

## Install
For fastest repair, replace src/components/ui/FreePeriodSortHeader.tsx only with the file from the patch. Alternatively apply the patch or extract full source. Run npm run lint, npm run build, then npm run dev. No SQL migration or database changes; prior EX-RC.3.8 SQL remains required.
