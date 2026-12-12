# NEO JADWAL V4.1 — EX-RC.3.8.6
Bulk Import — Room Inheritance Control

Baseline: EX-RC.3.8.5. No production changes executed.

## Behavior
- Data dan Impor → Impor Jadwal: default Kosongkan ruangan; alternative Ikuti ruangan jadwal master. The three existing replacement scopes are unchanged. Only selected dates/classes/JP are affected; empty lesson cells are still handled by existing cancellation markers.
- Already imported? Load the same ori matrix, select the same dates and replacement scope, resolve/review the preview, and click **Kosongkan Ruangan Saja**, not Impor. The separate ADMIN RPC updates only active incidental room fields in those exact keys. Missing rows skipped; repeat is idempotent; no subject/team/coverage/master/reservation rewrite. Any manually assigned room in the selected scope is also cleared after confirmation.
- CLEAR = null room + explicit boolean flag; INHERIT = null + false; SET = non-null room, trigger resets flag. Old incidentals keep their previous semantics unless selected for clearing. No historical backfill.
- Effective resolver, room grid, Badal relocation preview, public scoped projection and SQL room conflict checks respect the flag. Weekly draft materializes blank room as explicit clear. Named room assignment via existing relocation RPC resets flag. Existing schedule-version rollback restores flag (old snapshot defaults false).
- This removes erroneous room assignments, not physical occupancy; actual room routing still must be coordinated. Static master conflict warnings remain unchanged.

## Deployment gate
1. Backup production; install migration `supabase/migrations/202612120001_v4_1_exrc386_room_inheritance.sql` on staging after EX-RC.3.8 schema. Do not rerun old migrations. Existing v3 dated import endpoint stays available for old clients.
2. Run `release/exrc386/EX-RC.3.8.6-02-Verifier.sql` (all true expected); run `03-Staging-Smoke-Rollback.sql` on staging only. Review actual results before production.
3. `npm ci`, `npm run lint`, `npm run build`, `npm run test:exam`. Deploy new frontend after SQL. Test staff and guest schedules and reassign a room. An old frontend does not understand CLEAR; use new frontend with new schema.
4. For existing pengayaan 14–15 Dec: load same ori; choose both dates; choose original scope; review; click Kosongkan Ruangan Saja. Verify dates outside scope retain rooms and JP 5–6 remain unchanged from prior import. Do not reimport unless intentionally replacing lessons.

## Verification in sandbox
- 423/423 offline tests (Exam/EX, Badal workload, effective schedule, Supabase mappers, Jadwal Ruangan cutover); 11 new tests included. Strict typecheck of new domain tests passed.
- SQL contracts tested statically; actual PostgreSQL migration/verifier/staging smoke, browser UAT, full dependency install/build and production not executed. No PostgreSQL server available in sandbox; previous offline npm cache lacked Supabase dependency. SQL is a candidate migration, staging gate required.
- No new dependency or selection restrictions. Room-only action reuses reviewed matrix; it requires a valid mapped preview (not an unrestricted date-range action). Existing master/reservations/coverage stay untouched by new room-only RPC; regular import continues existing replacement behavior.
