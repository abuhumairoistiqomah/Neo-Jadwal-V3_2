# NEO JADWAL V4.1 — EX-RC.3.5
Baseline EX-RC.3.4. Business rules confirmed before implementation.

## Changes
- Multi editor: blank subject rows are excluded only in the committed plan. When no selected class has a nonblank subject, clear the room's active supervisor positions after confirmed Kirim. No draft teacher reset; partial subjects keep supervisors. Valid subjects with no teacher remain WAITING. No dummy data.
- Individual and bulk Clear controls change only local draft subjects; Reset and Cancel still work. Confirmation counts cancellations, and the batch clears rooms before assigning released teachers elsewhere.
- New ROOM_CLEAR branch inside existing staff-only, revision-checked atomic batch RPC. Soft archives both positions and associated active Badal, preserving their IDs, old subject rows and before/after audit. Leaves are untouched. Allows cancellation of the last Published room without using the single-editor SLOT_DELETE restriction. Historical names/subjects follow existing audit semantics; reactivation can replace current subject rows but audit persists. No table, extra RPC, polling or dependency.
- Homeroom and controlling are independent duties, unchanged by clearing exam cards. A cancelled exam day with remaining independent duties can still appear scheduled. Existing authorization, Finalized lock, date/mapping, swap and availability guards remain. Existing BC suppresses removed slots rather than broadcasting cancellation; audit log retains them. No change to regular mode.

## Install
Apply EX-RC.3.5-01-Migration.sql after EX-RC.3.4; read-only 02 verifier should return all true. Run 03 only on staging (synthetic rollback). Deploy matching frontend. Full PERSONAL preserves baseline .env.local; SHAREABLE omits it. No credentials in patch.

## Validation
- Offline TypeScript transpile test runner: 334/334 V4, including 9 new tests; 6/6 CSV HF1 separately. One old test updated from rejecting blank subjects to asserting ROOM_CLEAR, still checks duplicate teachers and invalid time.
- Strict domain tsc passes; 403 TS/TSX source files parsed without syntax errors.
- Full typecheck and build attempted; blocked by missing React, node types, Vite and dependencies. PostgreSQL runtime, browser and real data UAT not run; SQL smoke fixture supplied but not executed.
- UAT: clear all subjects and restore before Kirim; partial subjects; no supervisor WAITING; clear both supervisors, bulk day cancellation, no dummy data, pending/approved leave retained, active Badal archived, no active broadcast, cancellation rollback, reload, and normal swap regression.
