# NEO JADWAL V4.1 — EX-RC.3.2

Baseline: EX-RC.3.1-HF1 (includes the CSV 12-column test correction).

## Dashboard Guru — Edit Pengawas
- Admin/staff mode (existing ADMIN/WAKASEK permissions) only. EXAM_COMMITTEE and guest remain read-only. The existing server RPC staff authorization is unchanged.
- Edit appears on occupied master-supervisor cards in the teacher dashboard of a published exam. No Edit for empty sessions, homeroom, controlling, active Badal, approved leave, or finalized exams. Pending leave is checked on fresh staff reads and enforced by the existing RPC.
- One click opens the existing schedule editor in a fixed-target mode, with date, stored session code, displayed timing group, room, supervisor position, and original teacher retained. No session/time changes, archive, blank teacher or mapel editing through this shortcut.
- The existing autocomplete, daily/period workload, minutes, Badal count, availability, review flags and atomic swap preview are reused. Classes and subjects are passed from the fresh master slot without edits. Existing same-session swap limitations still apply.
- Fresh edit-day and Badal-day reads must agree on revision and match the displayed original and effective teacher/position. A stale or protected assignment cannot be saved. Existing RPC validates authorization, revision and conflicts again.
- Successful save uses SLOT_SAVE or SLOT_SWAP with the existing audit projection in Log Badal (Perubahan jadwal). It dispatches EXAM_CONTEXT_CHANGED and closes the panel. Changing the dashboard filter, event revision, or role closes an open editor. Selected teacher is retained; after reassignment, the old teacher may see an empty session.
- No new database migration; EX-RC.3 and EX-RC.3.1 migrations must already be installed. No new polling or startup data request. Two existing staff reads when opening an editor; one mutation when saving plus the existing refresh mechanism. Lazy-loads editor code.

## Validation
- 302/302 V4 offline tests passed (five new tests), compiled via global TypeScript transpileModule and run with node:test. This is not browser or end-to-end testing.
- CSV permission-statistics regression: 6/6 offline tests passed (HF1 retained).
- 395 TS/TSX files transpiled without syntax diagnostics; strict domain typecheck passed for examDashboardEdit.ts and imported domain files.
- Full project typecheck / Vite build and browser UAT require the local project dependencies; Vite is not installed in the current environment. No production database access or live permission verification was performed.

## UAT
1. Log in as Admin, select Dashboard Guru, select teacher with occupied slot: Edit on each eligible assignment.
2. Open ROOM 19, verify exact date/session/group/room/supervisor position; workload and available candidates appear.
3. Replace a free teacher; confirm and save; dashboard refreshes and Log Badal shows Perubahan jadwal. No Badal count change.
4. Select a same-session occupied supervisor: inspect swap preview, confirm both positions change; classes/mapel stay in place; audit shows both entries.
5. Verify no Edit on guest, committee, controlling, HR, Badal, approved leave, empty or FINALIZED. Check pending leave and stale/concurrent changes are blocked.
6. Verify cancel, filter change, mobile, language selection, Import Jadwal Ujian editor and existing Quick Add, then npm ci, npm run lint, npm run test:exam, npm test and npm run build.
