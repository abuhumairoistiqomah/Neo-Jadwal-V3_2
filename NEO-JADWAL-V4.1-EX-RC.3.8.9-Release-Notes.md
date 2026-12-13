# EX-RC.3.8.9 — Explicit Swap / Gabung Kelas

Baseline: EX-RC.3.8.8. Patch only touches editor and merge-related domain/tests plus package metadata. Can be applied over the parent PDF pagination hotfix 3.8.8.1 without replacing its export template. Full source is based on 3.8.8.

## Behavior
- Quick Edit (Hanya Tanggal Ini) and Weekly Effective Editor: Swap is explicit, no automatic conversion of ordinary Save into Swap.
- Gabung appears for selected newly assigned scheduled teacher with an existing session on the same date/day, period and clock. Alternating/rotation rows are excluded; overlapping custom periods alone are not a shared session.
- Merge takes the complete destination session (subject, whole scheduled teacher team, room and time) and explicitly marks all participating rows COMBINED. Source teacher replaced is released from the edited session; destination teacher is not moved. Other edited draft fields are not silently committed; confirmation explains adoption of target session. Original per-class notes and reasons are retained. Existing room differences within selected destination group adopt the previewed destination room.
- Quick Edit uses a fresh snapshot, version check and the existing atomic weekly draft RPC. Prior incidental rows are archived by that RPC and replacements created in the same transaction; master rows and leave/Badal history are not mutated. Effective-teacher differences due to leave/Badal are shown at confirmation. A Badal-only teacher is not automatically made the scheduled teacher.
- Weekly editor stages merge with Undo and existing draft conflict/revision handling. Candidate availability retains existing Badal rankings. A combined session counts as one JP per teacher per date.
- Permanent Quick Edit and exam supervisor editor unchanged; no new database migration or dependencies. No production changes.

## Validation
- 7/7 new tests, 55/55 focused tests, 454/454 Exam/EX offline suite (overlapping sets, not additive), using Node TypeScript transpilation loader.
- Strict domain typecheck passed; TS/TSX syntax check 4/4 passed.
- Full app lint/build, actual browser click-through, RPC execution on staging and production were not tested.

## Install
Extract PATCH over 3.8.8 (also compatible with 3.8.8.1). Run npm run lint, npm run build, npm run test:class-merge, npm run test:exam, npm run dev. Existing weekly draft RPC and previous migrations must already be installed. UAT: choose a busy teacher in the same JP/date, Gabung; verify both classes, room, team, effective Badal, workload, and ordinary Swap still work.
