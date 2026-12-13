# EX-BETA.3A.2 — Personal Session Display & Next Scheduled Date
Baseline: EX-BETA.3A.1 (including compatibility with the manual SQL room group fix).

## Changes
- Teacher Dashboard / Personal Exam Schedule: group by date and logical session. Keep every actual row, including controlling, original teacher replaced by Badal, and approved leave. Suppress empty counterparts. If no duty, use teacher master gender (IKHWAN/AKHWAT). Unknown gender shows one neutral card with both times when available; no gender guess. Shared session remains shared.
- Dashboard and schedule views default to today if it has published slots or controlling, otherwise earliest upcoming actual schedule. If none, show today (never jump backwards). Configured but unfilled session dates alone do not qualify. Date choice is manual until page, event, or WIB day changes; manual choice survives refresh. Automatic choice recalculates on existing refresh/reopen; no new polling. Waiting supervisor slots count as a scheduled exam.
- Existing public directory RPC includes teacher gender and distinct scheduled_dates (active slots or controlling). Calendar dates/sessions remain separately available. No new RPC or request. Old payload fallback uses configured dates and neutral gender; apply migration for complete behavior.
- Includes prior positional parameter hotfix for ejadwal_exam_room_group_v1 in additive migration, safe to repeat if already applied. No table, data, RLS grant, or identity modifications. No template changes.

## Installation
Backup and use staging. With EX-BETA.3A.1 installed, run SQL 01 and SQL 02. Apply patch or full source. Run npm.cmd run lint, npm.cmd run test:exam, npm.cmd run build, then UAT.

## Tests
Offline CommonJS transpilation: 385 TS/TSX files, no syntax diagnostics. Targeted V4 regression 258/258, 11 new tests. Strict domain tsc passed. One old source-contract test adapted to dateOptions list while still checking ISO option values and localized labels. Full npm lint/build attempted but missing local dependencies (React/Node type declarations/Vite). PostgreSQL migration, verifier, browser, RLS and live performance not run. No production deployment performed.

## UAT
- Salman with S1 Ikhwan and S2 shared: hide S1 Akhwat empty card. Preserve S2 and S3 empty.
- Ustadzah assigned Ikhwan: actual Ikhwan stays; empty split sessions use Akhwat. Reverse case likewise.
- No task: one card per logical split session according to gender. If unknown, neutral card.
- Badal, leave, controlling, and actual tasks in both groups remain visible.
- 6 Dec -> 7 Dec if the latter is next scheduled day; 12 Dec -> 12 Dec when no future schedule; 12 Dec -> 15 Dec after remedial schedule published and data refreshed. Today with school exam but selected teacher has no duties stays today. Manual date still selectable, refresh preserves manual selection.
- SQL verifier, localized labels, mobile, shared session, Mode Normal regression, npm build.
