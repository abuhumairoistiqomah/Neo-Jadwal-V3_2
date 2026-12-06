# NEO JADWAL V4.1 — EX-BETA.3A (staging candidate)

Baseline: EX-BETA.2. This supersedes the earlier EX-BETA.3 proposal; do not apply the old EX-BETA.3 migration or patch first. Both migrations use version 202612060007 and are alternatives. If the old migration has already been installed, stop and reconcile its schema before applying this release.

## Workflow
1. Continue using the original v0.3 workbook (the file at public/templates/exam-import-v0.1.xlsx is byte-identical to EX-BETA.2). Upload/import ordinary matrix, with the usual time rows. No new template required.
2. Open Import Jadwal Ujian > Edit Jadwal Ujian, choose date and existing shared session (S1/S2/S3 etc.). For a published event, check the existing review checkbox.
3. Expand Pisahkan sesi Ikhwan dan Akhwat, enter both start/end times, verify room and supervisor counts. Group comes from actual slot subjects joined to classes: master gender, suffix I/IKHWAN/A/AKHWAT on display_name or code. Conflicting, missing or mixed group is rejected. For controlling, a clear area label determines group; otherwise select it explicitly. Teacher gender is never used to classify a room.
4. Confirm and save. A transaction archives the shared session and its active slots and creates S1I/S1A (etc.) with the same room/teacher/position/subject assignments. Controlling keeps its record ID. Existing group clocks can subsequently be edited individually. No reimport required.
5. Standard reimport of a matching logical session on an already split date uses its two configured group times. This happens inside the locked import RPC; the initial Excel preview still reflects the shared logical sessions, so compare the final day after saving. The old optional explicit split row syntax is also supported, but is not the default template or required workflow. For ambiguous controlling area, reuse an unambiguous existing area/teacher mapping or identify the group in the existing header.
6. BC List Pengawas Hari Ini groups by logical session and prints 👨 Sesi IKHWAN / 👩 Sesi AKHWAT with actual clocks. BC Badal contains group/time. Shared days continue using the existing format. No WhatsApp messages are sent automatically.

## Important boundary / design deviation
The agreed ideal was retaining original physical assignment keys. This candidate does not yet implement a separate timing overlay on stable keys: the existing schema uses session_code in composite PK/FKs, so clean-session split creates new physical group keys and archives the old keys. No automatic leave or Badal history migration is performed. Any existing leave record (including archived/rejected) or Badal history attached to the shared session blocks conversion; do not delete such records to bypass this restriction. The migration itself does not rewrite existing schedules. Already split sessions can edit individual clocks, keeping their group keys. No automatic merge back. Existing normal mode unchanged. EX-BETA.3B unified WA leave workflow has not been implemented here.

## SQL installation
Backup and staging only until UAT. Run migration `supabase/migrations/202612060007_v4_1_exbeta3a_editor_split.sql` as postgres, then `SQL_VERIFY_V4_1_EXBETA3A.sql`. No automatic rollback: after split data is used, reverting keys needs an explicit migration. Deploy frontend from this release after SQL. Never execute this migration on top of the earlier EX-BETA.3 migration. Existing EX-BETA.2 source is the patch base.

## Validation actually executed
- Node 22 offline targeted V4 suite: 236/236 passed (includes 10 earlier split tests and 7 editor-specific tests); command: `node --experimental-strip-types --experimental-loader /tmp/exbeta-loader.mjs --test src/__tests__/v4*.test.ts` (local compatibility loader for extensionless TS imports).
- Strict TypeScript check of examSessionGroups, examMaintenance, examMatrixImport, examBroadcast, examControlling, examSchedule: PASS.
- Source syntax parse: 383 TS/TSX files without parse errors (before final equivalent React.Fragment key wrapper; final parse checked during packaging).
- `npm run lint` and `npm run build` attempted; missing React/Node/Supabase types and Vite in environment. Full project typecheck/build not verified; no live browser/PostgreSQL/RLS/concurrency test or benchmark. SQL tests are source contracts and verifier is read-only; no production writes. Do not treat as production-ready.
- PERSONAL `.env.local` byte-identical to EX-BETA.2; SHAREABLE excludes it. Patch includes only changed/new files and no credentials.

## UAT focus
- Run SQL/verifier in staging. Test ordinary and already split dates, 2 supervisors, unknown/mixed room group, ambiguous controlling, same-group overlap, cross-group simultaneous tasks, adjacent intervals, leave/Badal history guard, date overwrite/reimport retaining group times, archived slots excluded from stats and BC, permission of committee/guest, active session and duration, mobile and trilingual, full npm suite/build.
