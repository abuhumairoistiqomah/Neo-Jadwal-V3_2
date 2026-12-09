# NEO JADWAL V4.1 EX-RC.3.4 — Multi Schedule Editor
Baseline: EX-RC.3.3.2. Candidate for staging; no production verification.

## Changes
- Import Jadwal Ujian → Edit Jadwal Ujian (Multi), alongside existing import and single editor.
- One selected date, session checkboxes based on highest active session number in period (existing legacy split codes respected; Homeroom if present on date). Add next session, with new start/end times. Rooms from period room registry, natural order. Select all/clear selection for both.
- Cartesian session × room cards, including empty slots. First/second supervisor, mapped participating-class checkboxes, per-class subject, baseline workload stats and local same-session swaps. Existing two-person maximum retained. Swap source outside current room selection is automatically shown. Only dirty cards and new session times are submitted; deselecting a filter does not discard edits. Reset individual card or entire draft, Cancel discards after confirmation. Send confirms count and first 15 summaries. One successful submit triggers one context refresh; date selection preserved.
- Draft stays in component memory; not persisted across browser reload or switching to another app route. Browser unload prompt, protected local mode/event/refresh controls while dirty. No write until Kirim confirmed.
- New staff-only RPC read includes period codes; staff-only batch RPC checks event revision, same date, active Draft/Published, review, max 500 actions / 2 MB, and delegates to existing audited SESSION_SAVE, SLOT_SAVE, SLOT_SWAP writers inside a single transaction. Any exception aborts whole batch. No new tables; no change to historical records. The existing log and broadcast consume the resulting SLOT_SAVE/SLOT_SWAP audit. Additional guard preserves existing room timing group and checks new teacher leave at final group clock. Guest/committee denied by existing staff authorization. No new dependencies/polling/startup calls.

## Install
1. Back up and apply 202612090006_v4_1_exrc34_multi_editor.sql in staging after RC.3.3.2 migrations.
2. Run SQL_VERIFY_V4_1_EXRC34.sql (read-only) and SQL_SMOKE_V4_1_EXRC34.sql (staging synthetic rollback only).
3. Extract full PERSONAL, npm ci, npm run lint, npm run test:exam, npm test, npm run build, npm run dev. Deploy only after UAT.

## Validation evidence
Offline V4 suite: 325/325 (includes eight new tests). Exam-only suite 280/280. Last focused run: 14/14 (8 new + 6 CSV regression). Syntax transpile 401 TS/TSX files without errors; strict domain typecheck passed. Full lint failed due missing modules (React, Node typings etc); Vite build unavailable (vite not installed). PostgreSQL not available here; migration/verifier/smoke and actual browser, WhatsApp and timing/egress benchmarks not executed. Unit/source assertions are not a substitute for SQL or browser UAT.

## Scope and limits
- Multi is per date. Existing session time/split overlay edits, archive/reactivate slots or sessions, changing room-class mappings, and Badal remain in their original menus. Participant list uses already-mapped classes; uncheck removes participation, but at least one subject is required per non-HR saved slot. Empty teacher means WAITING, not archive. New session requires clock range; archived session restore must use single editor.
- Workload counts are the loaded baseline; they do not dynamically recalculate per unsent change. Teacher conflicts (including newly added session times) are checked again server-side. Local auto-swap supports different occupied rooms within the same stored session code. Moving a teacher to an empty target requires clearing/replacing source first; same-room position swap, arbitrary cross-code swaps, and changing existing timing group are outside this mode. Sequential validation within a transaction can reject an otherwise valid final plan if an intermediate operation conflicts; no partial persistence. Failed submission retains local draft. Large batches may be slow or time out; split by selected rooms/sessions if necessary. No live performance benchmark.
- Reuses existing permissions for Admin/Wakasek only, no new committee mutation rights. No changes to Mode Normal or Excel template. Existing broadcast still filters according to RC.3.3.1 rules, not every audit event is necessarily announced.

## UAT
- Date selection, period max session, add S4, room selection, choose all, empty cells, two supervisors, mapped class selection and subjects.
- Edit multiple cards; uncheck/recheck; verify unchanged DB before confirmation; Cancel/reset; send once; verify current date retained and dashboard refreshed.
- Same-session swap (including unselected source room), three-way swap, active Badal/leave conflict, invalid mapel, concurrent revision, failure on late operation (all rolled back), audit and broadcast after commit.
- Staff access, committee read-only, Draft/Published/Finalized behavior, mobile and full build.
