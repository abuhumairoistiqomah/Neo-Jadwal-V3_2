# NEO JADWAL V4.1 — EX06.6
## Exam master KBM warning suppression
Baseline: EX06.5. Frontend-only; no SQL migration.

- Filter only the advisory flag `Indikasi bentrok jadwal master KBM` after validating the shared exam Badal day RPC response. Controlling, Input Badal, embedded Log Badal editing and Tabel Jam Kosong consume that shared read. No effect on regular mode.
- Keep partial JP leave and regular restriction warnings, exam leave blocking, approved full-day regular leave, supervision/Badal and controlling conflicts, committee urgency rules and workload ordering unchanged.
- Update the Badal and publication guidance in Indonesian, English and Arabic. Actual school duties and exceptional try-out/KBM arrangements still require manual coordination through normal incidental scheduling; no automatic cross-context effective schedule check is introduced.
- SQL still computes the original advisory flag; it is suppressed in the frontend only. No new RPC, request, dependency, schema or server authorization changes. No database performance savings claimed.

## Verification
201/201 targeted V4 tests passed using global TypeScript transpile loader (3 new tests); strict typecheck of examBadal domain passed. Full project typecheck/build and runtime browser/Supabase not verified in this environment. No production changes.

## Install
Extract patch over EX06.5 or use the matching full source. No SQL. Run npm.cmd run lint, npm.cmd run test:exam, npm.cmd run build, npm.cmd run dev.
