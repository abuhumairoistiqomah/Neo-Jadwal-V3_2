# NEO JADWAL V4.1 — EX-RC.3.8.1
Sortable Free Period Tables & Legacy UI Restoration

Baseline: EX-RC.3.8 PERSONAL. Scope: frontend presentation only.

## Changes
- Normal and Effective Tabel Jam Kosong: default teacher name A–Z; click teacher header for A–Z/Z–A. Click JP 1–6 to sort the complete teacher rows by class code (natural numeric order), not subject. Repeated click reverses direction. Empty/leave-only/closed cells with no active teaching remain last in both directions. Equal class lists use teacher name ascending; combined class lists are sorted naturally and compared lexicographically.
- Effective sorting uses active effective assignments from the currently selected date, including local draft changes and Badal. Sorting and filtering do not write to the database or change assignments. Normal mobile cards have equivalent sort controls.
- Effective table restores the legacy soft header, subtle horizontal separators, rounded status cards, centered content, green check for free periods, and removes the heavy per-cell grid. Reguler/Insidental/Draft/Leave/Calendar distinctions and all edit actions remain.
- No SQL migration, no new RPC/table/dependency, no new business restriction. Existing EX-RC.3.8 migration still required if not installed.

## Verification
- Exam/EX suite: 342/342 PASS (includes 6 new tests).
- Focused regression (EX-RC.3.8, new sort tests, schedule experience and effective schedule): 43/43 PASS; overlaps with the Exam/EX count.
- Changed TS/TSX files: 5/5 syntax PASS; sort domain strict TypeScript check PASS.
- Tests executed offline using TypeScript transpile hook in a temporary CommonJS copy; no production database accessed.
- Full project typecheck, Vite build, browser visual UAT: not verified; npm dependencies not installed in this environment.

## UAT
1. Open Tabel Jam Kosong Normal; check Nama Guru A–Z, Z–A; sort JP ascending and descending, including class 02 vs 10 and combined classes. Check blank cells stay last.
2. Repeat in Jadwal Efektif and change day/week. Check search and only-changes filter; check Badal and calendar status.
3. Enter Multi Edit; swap/replace one session and confirm sorted rows update with the draft, no DB write until Simpan Semua. Verify Undo/Reset/Batal and Save still work.
4. Check borderless appearance, readability, sticky header and horizontal scroll on desktop/mobile; existing status colors and reason text remain.
5. Run npm ci, npm run lint, npm run build, npm run test:exam, npm run dev.

No master schedule or production DB changes. No public sharing performed.
