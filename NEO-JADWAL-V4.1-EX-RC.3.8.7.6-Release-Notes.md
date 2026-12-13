# EX-RC.3.8.7.6 — Remedial Day Priority
Baseline: EX-RC.3.8.7.5. 13 December 2026.

- Jadwal Kelas dropdown and search use one shared ordered option list. Visible temporary REMEDIAL classes appear first by day number (legacy or DAY labels), then alphabetically within day. Other classes keep their original alphabetical order. Existing week, archive and MASTER visibility rules are unchanged. Admin and Guest share the component.
- Separate operational SQL renames numbered remedial classes for the 14–15 December 2026 window only. It preserves UUID, code, dates, schedules and room assignments. A conflicting target name aborts the transaction. It is safe to rerun after success. It does not rename unnumbered classes or historical text snapshots. No schema migration required.
- Apply SQL via Supabase SQL Editor; expect eight verification rows if all eight numbered classes exist. Apply PATCH over 3.8.7.5 or use full source. Refresh data; rebuild/redeploy frontend for priority order. No dependency changes.

## Validation
- Temporary-class tests 54/54 (6 new), class-view regression tests 23/23. Executed offline via TypeScript transpile loader and Node test runner because project dependencies are not installed in this environment.
- Strict typecheck of new pure helper passed; syntax transpilation of 3 TS/TSX files passed.
- Full project lint/build, browser UAT, SQL execution and production data state have not been verified. No production mutation.
