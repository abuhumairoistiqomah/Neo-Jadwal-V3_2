# EX01B.1 - TypeScript release gate hotfix

Baseline: EX01B.

TS2698 in the summary test was reproduced using TypeScript 5.8.3 and Node type declarations. A negative assertion on an already narrowed object caused TypeScript to infer never, even though the predicate tests event identity in addition to shape. Each assertion now tests an independent response object and compares the boolean result. All five assertions remain.

Validation: isolated semantic typecheck (baseline compiler options and strict mode) passed; all 9 EX01B tests passed with Node test runner. Full project npm lint/test/build not executed; project dependencies unavailable.

Only src/__tests__/v4-1-ex01b.test.ts and this note differ from EX01B. No production code or SQL changes. Apply patch over EX01B and rerun npm.cmd run lint, npm.cmd test, npm.cmd run build. No new migration.
