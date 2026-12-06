# NEO JADWAL V4.1 — EX04A
Baseline: EX03B.1 (apply its migration first). EX03B UAT 30/30 reported by user; EX03B.1 individual UAT not reported.

## Scope
- Staff-only Input Badal (Ujian) and Tabel Jam Kosong (Ujian), lazy-loaded, accessible in both modes; dates and published periods selected independently.
- Waiting slots (unassigned or approved absence of effective teacher) and active replacements. Select, edit or archive Badal, required note and cross-context review. Original roster stays intact; current replacement is an overlay. Audit stores before/after on each mutation, including reassignment. A replacement who gets approved leave becomes waiting again. Archiving restores original roster; if original remains on approved leave, waiting returns. No Badal for HR in this release.
- Day matrix distinguishes exam-busy, exam leave (pending/approved or approved regular full-day leave) and free exam slots. Free does not guarantee availability. Candidate order: effective scheduled sessions in period, minutes, daily count, Badal count, name/ID. HR excluded from workload; these are scheduled/effective duties, not actual attendance. No automatic gender rule; candidate gender shown, cross-context check mandatory. No automated partial-JP, KBM, official duty or restriction validation yet.
- Public schedule includes original and effective identities, shows Badal; original and substitute can find it. Personal KPI counts effective teacher only. Public response excludes notes and phone numbers. Staff leave list includes affected original and substitute duties; leave submission shows effective duties. Published summary uses effective assignments; draft counts preserved.
- Server event-row locking and expected revision, permission checks, candidate conflicts within exam, pending/approved exam leave and approved full-day regular leave; no direct client writes. Ordinary manual editor cannot remove/change original teacher while active Badal exists or add teacher already assigned as substitute. Changing session time still uses EX03B.1 acknowledgement plus manual cross-context review. If leave is edited/archived, the overlay is intentionally retained until staff explicitly archives it; no silent reversion.
- One new private table, one private view, two staff RPCs; existing exam projections/maintenance updated. No regular table writes, no extra startup requests, no new polling/dependencies. Day read aggregates effective period workload and returns only selected day's slots and teacher matrix. Cross-client freshness via manual reload (existing context refresh also runs on visibility); no realtime guarantee. No benchmark.

## Install
Backup source and database. Apply EX03B.1 first if not installed. Run EX04A migration and read-only verifier, then matching source. Prefer staging; old source after migration does not distinguish original and substitute properly. Optional rollback refuses if any Badal or Badal audit exists; it restores EX03B.1 functions, not previous assignments.

## Verification
117/117 targeted V4 tests pass offline (8 new EX04A; domain and SQL/source contract checks). Isolated strict TypeScript 5.8.3 check for new tests/domain passed; TS/TSX transpilation syntax check passed. Full project tsc attempted, missing installed React/Supabase etc.; no claim of full build/runtime or live SQL verification. PostgreSQL migration and actual access/concurrency tests must run in staging. No production deployment performed.

## Next scope (EX04B)
Log Izin & WA (Ujian), scoped WA contacts for affected pair without teacher login, further cross-context availability validation, review of session shifts with assigned Badal, stronger operational refresh. EX05 full period analytics, EX06 committee role. Existing regular Badal unchanged.
