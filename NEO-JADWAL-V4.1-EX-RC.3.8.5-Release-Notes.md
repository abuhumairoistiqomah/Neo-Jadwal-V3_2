# NEO JADWAL V4.1 — EX-RC.3.8.5
## Unified Teaching Workload & Badal Parity
Baseline: EX-RC.3.8.4. Frontend only. No migration, RPC, dependencies or new selection restrictions.

### Audit finding
The baseline already uses Badal's `buildBadalWorkloads` and `projectBadalSlots`, which count unique teacher/date/JP rather than class rows. Duplicate counting of a combined class was not reproduced from the supplied source or controlled fixtures; the production snapshot and browser observation were not supplied. Do not claim the live symptom has been proven fixed. A separate ambiguous UI counter counted changed class rows, and the prior projection could estimate incorrect values for incomplete or ambiguous edits and non-teaching changes.

### Changes
- `resolveBadalWeekRows` now supplies both Badal regular and Multi Edit, using the same Monday–Friday school-week function. The selected day is reused, and other dates are resolved using each consumer's existing inputs. Multi Edit includes all staged changes across that week. Both retain the original unique slot workload engine.
- Show actual daily/weekly JP, unique JP numbers for the selected day, daily/weekly breakdown (`asli - kalender - izin + Badal = efektif`), and explicitly separate projected totals. Here 'asli' means underlying scheduled teaching after incidental resolution (not the recurring master alone). Projection is a total, not an extra amount to add to actual workload.
- Projection counts unique instructional slots; releases a swapped slot only when no other effective teaching occupies it, and handles changes to non-teaching duties. Incomplete subject/class, leave, other team selection, or ambiguous swap target uses current workload for ranking rather than an unsupported projected amount, and shows 'Proyeksi belum pasti'. Projection remains advisory. Existing eligibility checks and ordering rules retained; no new blocking rules.
- Multi Edit footer says 'baris kelas berubah' and save count says 'baris', not teaching JP. Five changed combined class rows can represent a single JP. Undo/Reset and persistence unchanged.
- No new database reads; Badal's separate approved-leave/constraint eligibility data is still not added to Multi Edit. Equal workload is expected for equal dates and equivalent schedule/log/calendar inputs, not snapshots taken at different times.

### Verification
- 374/374 tests passed: complete package `test:exam` file list plus Badal Workload tests, including 11 new EX-RC.3.8.5 tests. Executed using global ts-node ESM transpile-only loader offline, not npm's installed tsx command. Includes existing import.meta.url suites. New tests cover 2–5 combined MQ rows, team teaching, imported dated overrides, calendar/leave/Badal, day/week parity, grouped changes and Undo/Reset, swap, Homeroom projection and uncertain projections.
- Strict domain typecheck and strict typecheck of new test passed. Syntax diagnostics of five modified TS/TSX source/test files: zero. Full `npm ci --offline` failed: Supabase package is not cached. Full project typecheck, Vite build and browser UAT not verified. Production schedule not inspected or changed.

### UAT
1. Open Badal regular and Jadwal Efektif > Multi Edit for the same date/week before staging any changes. Compare actual daily/weekly totals and slot lists, using equivalent snapshots.
2. For five combined MQ classes in one JP, each team teacher has one JP, not five. Check actual JP list and daily/weekly breakdown. The weekly total can exceed the daily total because it spans five days.
3. Replace a teacher in a combined session. A free teacher's projected load adds one JP, not number of classes; after Terapkan ke Draf, actual draft load updates. Same-JP swap does not increase load. Check Undo and Reset.
4. Verify the footer says 'baris kelas berubah' and that an ambiguous swap does not show an invented projection. Check SearchableSelect and rankings on desktop/mobile.
5. Run npm ci, npm run lint, npm run build, npm run test:exam and npm run dev. If the live discrepancy remains, record teacher, date, JP and both dropdowns using the same snapshot.
