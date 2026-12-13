# EX-RC.3.8.7.1 — TypeScript hotfix
Baseline: EX-RC.3.8.7. No SQL/schema change.

- JadwalKelas: use the existing ClassWeekCell type as the explicit generic for Object.values, so the temporary class renderer can access period/items without unknown or any casts.
- Snapshot parity: add temporaryClasses fingerprint (code, name, gender, dates, active flag), preserve persistence-ID-independent comparisons, and normalize missing optional arrays to empty arrays. NonNullable and required mapped entries retain compile-time exhaustiveness.
- Three regression cases added to the existing temporary class suite: absent arrays, missing/changed classes, and ID-independent multiset comparison.

Install patch by extracting into the EX-RC.3.8.7 root and replacing matching files. Existing SQL migration remains applicable; do not rerun solely for this hotfix.

Validation: targeted tests 24/24 passed; strict snapshotParity typecheck passed. The six reported diagnostics are absent in the local full tsc output, but full tsc/build cannot pass here because project dependencies are unavailable. Run npm run lint and npm run build in the installed project before deploying.
