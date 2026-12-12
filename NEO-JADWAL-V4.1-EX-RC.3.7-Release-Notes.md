# NEO JADWAL V4.1 — EX-RC.3.7
Smart Teacher Swap & Universal Incidental Quick Edit

Status: staging candidate, not production validated. Baseline: EX-RC.3.6.1 PERSONAL.

## Changes
- Dated Quick Editor resolves actual scheduled teacher teams for a specific date, including incidental overrides. The effective date is selected by default when launched from a dated view. Incidental entry points lock editing to that date; master remains separate.
- Teacher replacement with one removed and one added teacher detects overlapping assignments by actual clock (fallback to JP if clocks unavailable). SWAP is indicated in candidate labels; independent conflicting sessions require a target choice. Confirmation describes both class groups and residual conflicts/leave/badal. No additional subject-competence blocking rule.
- Swap carries all rows of each inferred teaching session, replaces only the selected teacher, and preserves other team members and lesson metadata. The SQL RPC validates expected slot IDs and teacher sets before changing either side. For a regular destination, it creates a dated override rather than changing master.
- Dashboard Guru, Jadwal Kelas (desktop and mobile), Jadwal Pribadi (lesson detail), and active entries in Jadwal Insidental connect to the same Quick Editor. Blank dated class slots have a create-incidental action.
- Existing individual incidental editor remains the fallback for entries not active on that date. New assignments can still be created in that editor.
- Existing permissions remain: the shared Quick Editor and swap RPC require ADMIN. No direct database updates were performed.

## Operational boundaries
- Smart Swap is date-specific. Permanent master editing retains its previous behavior; it is not an automatic permanent swap.
- One teacher pair per swap. Multiple teacher changes or an assignment that is only a Badal are not treated as an automatic swap. Existing warnings/operational editing remain available. The feature swaps scheduled teaching assignments, not leave or Badal records.
- Multiple independent destinations must be selected explicitly. Residual conflicts and related leave/Badal are warnings for the admin, not silently resolved. Actual-clock overlap, class grouping, and remaining-conflict preview are client-side; SQL checks role, slot identity, teacher-team identity and pair consistency, not a complete database-wide operational conflict re-evaluation. This needs staging/browser UAT, including concurrent edits and mixed-class combinations.
- Swaps are teacher-only; if other lesson fields were changed in the same draft, confirmation explicitly says those other changes are not included. Save other changes separately.
- The new interface uses Indonesian strings. New strings are not yet fully translated to English/Arabic.
- No table or dependency added. One RPC per confirmed swap, plus the existing refresh. SQL uses existing tables, transaction locks and audit/version capture. Migration installs functions only.

## Deployment
1. Apply migration `supabase/migrations/202612110003_v4_1_exrc37_dated_teacher_swap.sql` after EX-RC.3.6.1. Run SQL_VERIFY_V4_1_EXRC37.sql, all booleans true.
2. Run SQL_SMOKE_V4_1_EXRC37.sql only in staging; it uses synthetic lessons and rolls back. Verify actual PostgreSQL behavior before production.
3. Extract personal source into a clean development checkout. Preserve .env.local privately. `npm ci`, `npm run lint`, `npm run build`, `npm run test:exam`, `npm run dev`.
4. Complete browser UAT before production deploy. Do not treat offline tests as a substitute for actual SQL execution.

## Validation performed
- 10 new feature tests pass. Exam suite including new feature tests: 318/318. Additional class timetable wiring suite: 5/5, total combined 323/323. Focused RC3.6/RC3.6.1/RC3.7: 27/27 (overlapping with exam suite).
- Syntax transpilation: 409 TypeScript/TSX files, 0 syntax errors. Strict isolated domain typecheck passed. Full project typecheck attempted but unavailable dependencies cause errors; Vite build attempted, vite not found.
- One earlier static wiring assertion was adjusted to accept explicit forwarding of the new datedOnly property; a new test verifies the property is actually forwarded.
- Four legacy test modules using import.meta.url cannot run in the offline CommonJS harness (also fail on baseline); not counted as passed. Full regression suite not rerun in the actual npm environment.
- PostgreSQL runtime, browser UAT, live refresh and concurrent admin tests not executed. No claim that production is verified.

## UAT
- Verify SQL migration and read-only verifier, run staging smoke/rollback.
- Admin opens existing imported lesson from teacher dashboard, class timetable, personal lesson detail, incidental admin. Correct date and current team; guest has no edit button.
- Available teacher replacement still uses normal save. Occupied teacher triggers SWAP; verify both sides, preserved class/subject/room/time and team order. Test cancellation and no duplicate teachers.
- Test combined source and destination, a teacher with two independent target sessions, overlap across JPs, and no overlap at adjacent clock boundaries.
- Swap with regular destination creates only dated override. Next week's master remains unchanged. Verify actual timetable, teacher workload, room view, and free-period view refresh.
- Test active leave/Badal, real calendar holidays, stale team changes and atomic rollback. Do not assume warning automatically resolves Badal.
- Reopen formerly blank imported JP from class timetable; existing genuine calendar event stays intact. Reimport RC3.6.1 continues to work.
- Run full typecheck/build and multilingual/mobile checks; validate no regressions before production.
