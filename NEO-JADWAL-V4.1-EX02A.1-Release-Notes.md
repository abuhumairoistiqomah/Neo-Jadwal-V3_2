# NEO JADWAL V4.1 — EX02A.1

TypeScript release gate hotfix, based on EX02A.

## Changes
- ExamDataReadiness: move the revision-dependent React key to a keyed React.Fragment, keeping the importer remount behavior without passing key as a component prop or adding a DOM element.
- ExamMatrixImporter: explicitly type Object.entries<string> for the existing ExamMappings string-valued records. No cast to any, no suppression.

## Verification
- TypeScript 5.8.3 project diagnostics reproduced both reported TS2322 errors before the patch; after the patch neither occurs. Remaining diagnostics are unchanged by category; dependencies (React, XLSX, etc.) are unavailable locally, so the full project check is not certified.
- All source TypeScript/TSX transpiled without syntax errors.
- Offline transpiled Node V4 regression tests: 75/75 pass (includes EX02A).
- No production React browser test, npm build, or Supabase operation performed.

## Installation
Extract the PATCH over EX02A, or use a full source ZIP. Run npm.cmd run lint, npm.cmd run test:exam, npm.cmd test, npm.cmd run build. No database migration or dependency change. Rollback: restore the two components from EX02A.
