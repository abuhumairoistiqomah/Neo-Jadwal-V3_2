# NEO JADWAL V4.1 — EX-RC.3.8.3
## Context-aware weekly teacher picker
Baseline: EX-RC.3.8.2. Frontend only; no migration or RPC changes.

### Changes
- Weekly Effective Editor replaces plain native teacher select with existing SearchableSelect component. Search by teacher name, subject, class or status. All candidates remain selectable under existing validation rules.
- Labels use effective draft rows for the chosen date and actual interval (including different JP overlaps), not the recurring master or the visible table filter.
- Show current session, Kosong, Mengajar (subject, JP, actual time, classes), Izin and Badal. Combined sessions use shared teaching-session identity. All matching duties are shown. Current session first, free teachers next, other teachers alphabetically. Existing swap logic determines SWAP hints for eligible single replacement; Badal-only duties are not presented as swap targets.
- Selected member updates the local form only; Apply to Draft and Save All remain unchanged. No extra database calls, no new restrictions, no changes to master schedule.

### Verified offline
- Exam/EX tests: 349/349 (includes seven new tests). Focused weekly/sorting/picker suite: 25/25 (overlapping count).
- TypeScript syntax: three changed source/test files, zero diagnostics. Strict domain typecheck passed.
- Full application typecheck, Vite build and browser UAT not run (dependencies unavailable in sandbox). No database operation performed.

### UAT
1. Open Tabel Jam Kosong > Jadwal Efektif > Multi Edit (admin).
2. Open an occupied session. Search for a teacher name, subject or class; inspect Kosong, Sesi ini and Mengajar labels with class and time.
3. Verify combined classes, overlapping different JP, leave and Badal labels. Swap hint should appear only for a single replacement with an existing scheduled target.
4. Apply a swap to draft, reopen another session, verify labels reflect draft rather than saved data. Check sorting/filtering, undo and reset. Confirm no database write before Simpan Semua.
5. Run npm run lint, npm run build and npm run dev; check dropdown scrolling and keyboard search on desktop/mobile.
