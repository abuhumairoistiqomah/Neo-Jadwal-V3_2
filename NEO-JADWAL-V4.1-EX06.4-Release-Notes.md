# NEO JADWAL V4.1 — EX06.4
## Flexible matrix parser and in-app cell correction
Baseline: EX06.3. No SQL migration, new dependency, or change to the existing database validation.

### Changes
- Accept INT/INTER, compact grade and stream (3MQ, 7AE), grade ranges (7-9 AE), grade lists with a shared stream (10 & 12 AE, 4 DAN 5 MQ), and redundant gender suffixes in class selectors. Ranges intersect with the current room header; a specifically named class not in the room remains invalid. Original header identities are retained for mapping.
- Preserve (TEMATIK) as a subject qualifier. A single trailing implicit subject following explicit groups and a final supervisor group can be assigned to remaining header classes, with a review warning (Y9). No guessing when the explicit groups do not match or no remaining classes exist.
- Controlling accepts one or two teacher names directly, or the existing CONTROLLING (teacher) syntax. Identity resolution and double-booking checks still apply. The existing maximum two teacher tokens per cell remains.
- Add in-memory cell corrections by address (e.g. AD22). Error list exposes correction shortcuts; arbitrary existing cell addresses can be loaded to fix both sides of a conflict. Reparse and revalidate after each edit, retain date and identity mappings, reset confirmation and preview page. Clearing cells requires explicit confirmation. The original Excel is unchanged. Save remains blocked while a correction is open or any blocking error remains.
- Split-class and double-booking errors identify both source cells. Formula errors, genuine scheduling conflicts, unresolved identities, and server protections remain blocking. Warnings alone do not block.

### Verification
- Parsed the actual uploaded workbook's saved cell values from the XLSX XML, using a simulated identity master built from header classes and teacher tokens (not production master). Same synthetic master and 7–11 December 2026 date mapping: EX06.3 produced 119 errors, EX06.4 produced 5 errors and 1 warning. New parser resolves 465 supervisor positions, 1053 class-subject pairs and 32 controlling duties before final validation. This is a preview, not a successfully saved import.
- Remaining errors: AD22 #REF!; ASYSYIFA in E10 and AP10; 12 MQ AKHWAT subject mismatch AN10 versus AP10/AQ10; 3 MQ IKHWAN mismatch H22 versus J22. Y9 implicit subject warning. Production mapping may reveal additional errors. Actual workbook not modified or included in packages.
- 192/192 targeted V4 offline tests passed (10 new). TypeScript 5.8.3 strict domain check passed; TS/TSX syntax transpilation 369 files passed. Full project typecheck, actual SheetJS XLSX browser upload, React runtime, Vite build, Supabase transactions and performance benchmark not verified.

### Install
Extract PATCH over EX06.3 or use matching full source. No SQL. Run npm.cmd run lint, npm.cmd run test:exam, npm.cmd run build, then npm.cmd run dev. Test on a draft or staging date before overwriting published schedules. Existing overwrite warnings and database protections stay in place.
