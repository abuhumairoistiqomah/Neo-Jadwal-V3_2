# NEO JADWAL V4.1 — EX06.2
Header-aware Class Matching | baseline EX06.1

## Changes
- Resolve class tokens against the current day and room header first, using existing leading-zero/case/whitespace normalization. Exact header token takes precedence over global master names.
- Grade + stream shorthand (e.g. `10 AE`, `11 MQ`) selects all matching header classes, not other rooms or the global school roster. Grade + stream + section shorthand (e.g. `10 AE 1`) requires a unique matching header class. A full class outside the header still blocks. Unmatched abbreviated class with no known identity blocks rather than requiring a global shorthand mapping.
- Expanded header tokens use existing master identity mapping. A header that cannot be resolved still requires manual mapping. Duplicate or conflicting class subjects still block.
- Allow comma between explicit subject/class groups, and a final bare supervisor name only if already recognized in master or mapping. Unrecognized bare supervisor requires parentheses; no guessing. Parenthesized dual supervisors remain supported.
- All class/subject associations retain the existing payload and SQL contracts. No database, RPC, template, or regular-schedule changes.

## Install
Apply PATCH to EX06.1 (including its migration), or use full PERSONAL locally. SHAREABLE excludes `.env.local`. No additional SQL. Existing published data is not modified until admin imports and confirms. Published date replacement safeguards remain active. Run `npm.cmd run lint`, `npm.cmd run test:exam`, `npm.cmd test`, `npm.cmd run build`, then test preview on staging before confirming imports.

## Verification
- 179/179 V4 tests passed in offline CommonJS-transpiled Node test runner (explicit relative .ts import paths adapted in temporary output only).
- 12 new parser tests include screenshot-derived cells, full/short classes, local grade group expansion, ambiguous section blocking, outside-room rejection, duplicate protection, dual supervisors, and per-day headers.
- TypeScript 5.8.3 strict typecheck of changed domain and new test passed with global Node typings.
- 367 TS/TSX files transpiled with zero syntax diagnostics.
- No installed project node_modules; full project lint/build, browser XLSX upload and live Supabase execution were not tested. Screenshot-derived inputs and synthetic master identities were used, not a live workbook or production roster. No production writes.
