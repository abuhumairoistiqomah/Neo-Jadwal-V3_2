# EX-RC.3.7.1 — Human-readable Bulk Import Reason
Baseline EX-RC.3.7. Adds optional, deliberately public bulk-import description (e.g. Pengayaan). No new business restriction. Existing manual incidental reason policy remains.

- DatedScheduleImporter: optional reason field, confirmation includes entered reason; resetting reviewed when edited. The field warns the label is visible to teachers and guests, not suitable for private data.
- RPC v3: stores trimmed reason in the normal reason column and the new public_import_reason column. Blank is NULL. Technical batch identifier stays in audit entity ID and empty-slot marker metadata; existing v2 remains callable. Reimport remains atomic; archives previous scoped incidentals, supports clear-only, and never writes schedule_master.
- Public V5 scope: only explicitly public import label is projected as reason; private leave, constraint and ordinary manual incidental reasons remain redacted. Versioned snapshot already delegates to V5. Old fallback V4 is unchanged. The public label is the original batch context; later manual reason edits do not publish private text. Reimport to change the public batch label.
- Teacher weekly view / Dashboard use existing reason presentation; class schedule now displays reason on desktop/mobile. Legacy exact generated DATED-IMPORT reason is hidden in quick editor and incidental admin. No arbitrary relabeling of old imports.
- Explicit blank special note overrides inherited master Native notes; mapper preserves distinction between NULL and blank. A narrow before-update trigger preserves explicit blank across normal edits; version rollback bypasses that trigger. Version rollback restores public_import_reason from snapshot, older snapshots default to NULL.
- No new tables, dependencies, or extra import requests. One nullable column, one new import RPC, one note-preservation trigger; existing public projection and rollback functions updated. No production data touched by this delivery. SQL installation adds the column and definitions, does not rewrite existing lesson data.

## Install
1. Baseline EX-RC.3.7 migration and earlier migrations must be present. Apply 01 on staging, run 02 verifier and 03 staging smoke/rollback. Verify all columns true.
2. Deploy new frontend after staging UAT. npm ci, npm run lint, npm run test:exam, npm run build, npm run dev.
3. Reimport existing 14–15 Dec schedule with reason Pengayaan to apply label to that batch. Choose exact overwrite scope; note blanks clear slots only within chosen scope. Do not reimport stale files after manual edits without comparing preview.
4. No automatic update of older batches. No direct production action taken.

## Verification
- Offline focused regression: 66/66 PASS (including new 6/6).
- Offline Exam/EX suite: 324/324 PASS (includes new tests). Overlapping suites, not additive.
- TS/TSX transpile syntax: 410 files, zero syntax errors.
- Full project lint/build attempted but dependencies unavailable (React, Node typings, Vite etc). No full typecheck or browser UAT claimed. No PostgreSQL execution or live deployment; SQL contract tests are not DB runtime evidence.

## UAT
- Migration + verifier + staging smoke succeed.
- Upload/Paste: optional reason field appears; enter Pengayaan, review and commit. Check teacher, class, room, dashboard and guest views; no UUID is displayed.
- Quick Edit shows Pengayaan for new import, not legacy generated code. Normal manual reason remains available.
- Import blank reason; confirm no added display note and no inherited Native from master.
- Reimport Remedial to same scope; no duplicates. Clear a slot and refill; master unchanged.
- Guest cannot see private manual reason or leave reason; only original public import label is visible.
- Swap preserves original public label, timing, teams and master. Verify version rollback restores the label and earlier versions without label still work.
- Typecheck and browser UAT before production.
