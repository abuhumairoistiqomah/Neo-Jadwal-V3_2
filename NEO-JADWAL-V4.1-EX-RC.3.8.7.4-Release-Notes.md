# EX-RC.3.8.7.4 — Temporary Class Plain Subject Input
Baseline: EX-RC.3.8.7.3.

- Explicit native text field, spell check, autocomplete, auto-correction and auto-capitalization disabled. No text transformation on input; existing trim at save remains.
- Memoized timings and teacher picker subtree; typing the subject no longer rebuilds all teacher availability options. Stable teacher arrays for empty slots and stable assignment updater. Date, gender, timing, availability refresh and teacher changes still update the appropriate UI.
- Existing Badal, leave, workload, save recheck, JP 1–6 and no-Homeroom rules unchanged. No SQL changes or new dependencies.
- 38/38 targeted tests passed using offline ts-node (three new tests: source assertions and slot construction). TS/TSX transpile syntax checked. These are not browser interaction tests. Full lint/build and device typing UAT not verified (dependencies unavailable). Actual root cause of typing failure has not been reproduced on the user's device.

Install patch over 3.8.7.3, preserving project folders; npm run lint; npm run build; npm run dev. No migration required. UAT: type, insert spaces, paste, delete, edit in the middle, switch date and return, confirm teacher availability remains correct; save.
