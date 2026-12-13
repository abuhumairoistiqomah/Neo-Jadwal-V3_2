# NEO JADWAL V4.1 — EX-RC.3.8.4
## Workload-aware teacher recommendation
Baseline: EX-RC.3.8.3. Frontend only. No database migrations, new RPCs or restrictions.

### Changes
- Candidate labels retain effective duty (subject, classes, time, SWAP, izin, Badal). Add separate daily and weekly teaching JP, match indicators, and a projected JP hint when a free replacement or unambiguous swap changes load. Search includes the new details.
- Reuse Badal's `buildBadalWorkloads`, `projectBadalSlots`, class-gender preference, and recommendation day index. The effective week is resolved once per draft revision. Counts cover Monday–Friday in the chosen week, including staged changes across days, incidental overrides, calendar and matched leave/Badal. One date+JP per teacher; team teaching counts for each member; combined classes do not multiply load; JP0/Homeroom excluded.
- Badal-inspired recommendation ordering: current session first; free normal candidates, free ITBA without companion duty that day, free high daily load (>5 JP), busy/swap, and leave. Within groups, gender rank precedes score, then projected daily and weekly loads ascending and name. Match score: semapel +100, shared rumpun +50, same jenjang +20, homeroom -15, management -100, target companion +160, ITBA adjustment +15/+5 and -50 without companion duty, daily >5 -150, projected weekly >24 -250. Empty metadata does not count as a match. Rumpun/jenjang compared to original teacher at edited team position when present; a new/additional slot without original teacher has no such reference. Mixed-gender combined classes use neutral preference. No separate commission field exists in inspected Teacher model; existing rumpun is used as in Badal.
- Unlike Badal, busy candidates remain selectable for Smart Swap. No new restrictions, no new queries, no changes to saved Badal workflow. Existing weekly snapshot/logs are used; separate approved-leave and duty/constraint reads used by Input Badal are not added. Actual workloads reflect existing resolver inputs, not a new official-duty eligibility audit. Projection is advisory, not a guarantee of final eligibility.

### Verification
- Exam/EX and Badal workload selected regression: 363/363 (includes 8 new tests). Focused weekly/sorting/picker tests: 33/33 (overlap with 363).
- Two additional UI/search suites: 11/11. One legacy module using import.meta.url could not run under the offline CommonJS runner (exports is not defined in ES module scope); not counted as passing.
- Strict domain typecheck passed; five modified source/test files transpile with zero syntax diagnostics. Full npm ci offline failed because @supabase/supabase-js is not cached. Full project typecheck, Vite build and browser UAT not verified. No database changes.

### UAT
1. Tabel Jam Kosong > Jadwal Efektif > Multi Edit; select a lesson and open teacher dropdown.
2. Verify name, actual duty, daily/weekly load and match indicators. Check sorting against Badal preferences; test a combined class and a team teaching session.
3. Stage a replacement and swap; open another lesson. Verify daily/weekly load changes without saving. Undo and reset should restore original load. Check week navigation and Friday scope.
4. Check teacher with leave, Badal, high daily/weekly load and cross-gender candidate. No new selection restriction; existing validation remains.
5. Run npm ci, npm run lint, npm run build, npm run test:exam and npm run dev. Verify dropdown scrolling and keyboard search on desktop/mobile.
