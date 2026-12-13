# NEO JADWAL V4.1 — EX-RC.3.1
Baseline: EX-RC.3. Hotfix TS2322 & audit-based schedule-change log.

## Changes
- Move React reconciliation key from ExamQuickAddSupervisor props to keyed React.Fragment, preserving remount when event/date/room/session selection changes.
- Extend existing authenticated `ejadwal_exam_log_day_v1(uuid,date)` RPC with `schedule_changes`, projected from the existing maintenance audit. Staff/committee read gate and period/date scope retained. No raw audit payload or actor ID sent to client.
- Log Badal Ujian shows separate blue read-only cards labelled `Perubahan jadwal`, with prior and new teacher, room, session, supervisor position, and change timestamp (WIB). A swap shows two cards. New assignments, teacher removal and archived slots are included when teacher identity actually changes. Subject-only edits/no-op saves are excluded. Earlier compatible audit records are visible without backfill. Teacher labels resolve current master names (audit stores IDs); draft edits can be visible once event is published. Initial bulk import/reimport and session edits are not projected. HR is excluded.
- Actual Badal records, edit/archive controls, BC Badal and workload/analytics formulas unchanged. Log count includes separate change cards. No new RPC request or polling, no new table/index or mutation path. Extra read payload proportional to changes for the selected event/date. Query cost not benchmarked.
- ID/EN/AR labels. Frontend accepts legacy RPC without schedule_changes; install migration for feature.

## Installation
1. Backup and use staging; EX-RC.3 migration is prerequisite. Run 01 migration, then 02 read-only verifier.
2. Run 03 smoke test only in staging. Requires staff, published/finalized event, and two teachers. Inserts synthetic audit rows in a transaction and rolls them back; no schedule rows modified. This tests projection, not swap transaction itself (covered by prior RC.3 smoke).
3. Extract PATCH over EX-RC.3. No deletion needed. Run `npm.cmd ci`, `npm.cmd run lint`, `npm.cmd run test:exam`, `npm.cmd run build`. Deploy only after UAT.

## Verified locally
- 297/297 V4 offline tests passed (291 baseline + 6 new), using global TS transpilation and Node test runner. 393 TS/TSX files transpile without syntax diagnostics. Strict typecheck for examOperations/examBroadcast passed.
- Full lint and build attempted but blocked by missing React, Node types and Vite dependencies; the reported direct `key` prop is removed, but full project typecheck and runtime remain unverified.
- SQL migration, verifier and smoke not executed here (no live PostgreSQL). SQL static contract tests only. No production mutation performed.

## UAT
- Quick Add opens/resets on different rooms or sessions; original TS2322 no longer occurs in installed full project.
- Direct replacement A -> B shows original/new names with Perubahan jadwal; mapel-only edit does not create a change card.
- Swap ROOM 2/4 shows both positions; Quick Add and archive log show correct prior/new assignments.
- Existing Badal retains its color and controls; no Badal count/BC change; committee can read log and cannot mutate; guest cannot call RPC.
- Filter date/event; historical audit entries resolve; browser/mobile; full build.
