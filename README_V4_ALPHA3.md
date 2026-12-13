# NEO JADWAL V4 — Alpha 03: Schedule Experience

Baseline: Alpha 02 PERSONAL, user UAT 10/10 PASS. This release changes presentation for the seven timetable, calendar and availability pages. No migration or dependencies added. No App routing, domain, repository, auth or HF11 cache changes.

## Changes
- Teacher, class and room weekly pages: local mobile day focus (all days default), weekday navigation, selected-week date chips, today shortcut only when the actual school date is included, scroll hint, keyboard-focusable desktop table, sticky reference column. Master mode remains undated. Desktop rows remain complete; all schedule annotations, modals, status and existing edit controls are kept.
- Class PNG: export an offscreen clone of the existing complete desktop table, force desktop grid visible, remove mobile-day list and always clean up the staging host. Teacher PNG keeps existing full-grid staging. No changes to generic export utility. Actual image generation needs local UAT (including 320px mobile, Friday and combined classes).
- Education calendar: jump to today, selected/current date semantics, mobile event count, no false empty state on request failure. Existing month fetch and event access policies retained; moving to today's month may invoke the existing month fetch.
- Availability: responsive tabs with aria-pressed, keyboard focus for table, visible/total search count, original availability definition unchanged. Free periods are not guarantees of real-time availability.
- Six new static/source contract regression tests; translations ID/EN/AR for new labels. Existing partially untranslated UI not comprehensively retranslated.

## Validation
69/69 targeted offline tests passed, including all 6 new contract tests; 10 changed TypeScript/TSX files passed transpile syntax checks (not full typecheck). Tests use global TypeScript transpilation and Node test runner, not npm/tsx. Full suite comparison timed out at the same section on both baseline and candidate; 3 recorded failures matched up to that point, no complete full suite result. Dependencies are not installed and npm cache is empty; no Vite build, full typecheck, browser React runtime, actual PNG output, Supabase or production benchmark verification. No database writes. Package lock remains unchanged from Alpha02; npm install recommended.

## Install / release gate
Use a new development folder or branch. PERSONAL contains original .env.local; never commit/share it. SHAREABLE and PATCH exclude that file. No SQL to run. Extract full source or overlay PATCH onto Alpha02. Run npm.cmd install, npm.cmd run lint, npm.cmd test, npm.cmd run build, npm.cmd run dev. Use staging for writes.

## UAT
- Teacher and class: normal vs effective, previous/next/default week, Friday and combined/alternating/Badal/leave/calendar details.
- Mobile: All days, day selection, prev/next boundaries, today shortcut, switching weeks and changing teacher/class; desktop grid always full.
- PNG: teacher and class export from desktop and phone with one day selected, verify full Monday–Friday table and readable annotations.
- Room: week navigation, event reservations, conflict details, authorized room edit (staging), mobile day focus.
- Education calendar: selected date, prev/next month, today, private event access, loading/error vs no agenda.
- Availability: individual/table/all teacher filters and visible/total results.
- Trilingual and mobile widths; Dashboard/Intelligent Cache regression.

Rollback: restore Alpha02 source. No database changes to roll back.
