# NEO JADWAL V4.1 — EX06.3
Searchable Master Mapping | baseline EX06.2

## Changes
- Replace native teacher and class mapping selects in ExamMatrixImporter with the existing Dashboard Guru SearchableSelect. Type part of a name or class code, then select an actual master record. The arrow still opens the options; keyboard navigation is inherited from the shared component.
- Preserve active-only options, candidate-first sorting, selected IDs, per-import mapping scope, and existing normalization/validation. Typing alone does not assign a master ID.
- Add per-row Reset in addition to the existing global Reset pemetaan. Selection and reset clear import confirmation and return preview to page one, requiring fresh review.
- Add localized class search and reset labels (ID/EN/AR). No shared autocomplete changes, parser changes, SQL, RPC, or extra network requests.

## Install
Apply PATCH to EX06.2, or use full PERSONAL locally. SHAREABLE excludes .env.local. No SQL required. Run `npm.cmd run lint`, `npm.cmd run test:exam`, `npm.cmd test`, `npm.cmd run build`, and `npm.cmd run dev`.

## Verification
- 182/182 targeted V4 tests passed in offline CommonJS-transpiled Node runner (three new source contract tests).
- TypeScript 5.8.3 transpiled 368 TS/TSX files with zero syntax diagnostics.
- Full project typecheck attempted but blocked by missing installed project dependencies (including React and XLSX). Browser interactions, mobile rendering, Vite build, and live import not tested here. No production writes.

## UAT
Type a partial teacher name and class code; select a result; correct an existing mapping; reset a single row; verify other rows remain mapped; verify unmatched text cannot create an ID and preview confirmation resets; verify both desktop and mobile, and the existing EX06.2 import behavior.
