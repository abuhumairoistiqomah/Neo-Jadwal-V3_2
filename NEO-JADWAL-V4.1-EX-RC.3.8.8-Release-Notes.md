# EX-RC.3.8.8 — Parent-Friendly Class Schedule Export
Baseline: EX-RC.3.8.7.6. Frontend only; no SQL migration, no new dependencies, no database writes. Scope is Jadwal Kelas (regular and temporary, admin and guest when the existing class page is accessible). Other operational export pages are not changed.

## User workflow
1. Open Jadwal Kelas, choose the class and target week.
2. Use **Bagikan Jadwal ke Orang Tua**. Choose all active days or one date.
3. **Unduh PNG (HP)**: isolated standalone HTML template, fixed 360 CSS px at scale 3 (1080 px raster width), white background, no external font, no Tailwind styling, no screenshot of operational grid. The existing operational PNG remains available.
4. **Cetak / PDF**: opens a standalone print-friendly HTML view, then click Cetak / Simpan sebagai PDF and choose Save as PDF in the browser print dialog. This is not a direct PDF download. It relies on browser/OS printing and popup support; output is selectable text in Chromium testing.
5. For WhatsApp, use daily export when a weekly picture is too long, and send as document to avoid image compression. There is an 8192 px height / 14 MP safety cap; if exceeded, select one day or print/PDF. The receiver does not need to run HTML or open NEO JADWAL.

## Data and presentation
- Parent export uses existing `classWeekMap` from `buildClassWeekMap`, always effective and dated, even if the operational master view is selected. No parallel resolver.
- Actual time, full subject labels, effective teacher names (existing nickname convention), rooms when present, safe public Pengayaan label, and academic activities. No private leave reasons, no internal Badal/insidental labels or legend. Missing effective teacher is not replaced with master teacher.
- Regular-class breaks only when compatible with actual timed sessions; regular Friday Al-Kahfi follows existing morning policy when appropriate. Regular Friday master JP4+ hidden for grades 1–11; explicitly dated rows remain visible. JP0 retained only if a real regular-class row exists; temporary classes exclude JP0, do not get inferred regular breaks, and only show active dates.
- Repeated calendar activities consolidated, preserving distinct actual time intervals; whole-day calendar-only events without rows show calendar scope, not invented clock times. Technical empty import markers excluded.
- No inferred pickup time: a notice directs parents to the school's pickup announcement. Temporary class includes note that only assigned students attend.
- PNG typography: 17 CSS px subject, 13 CSS px metadata and time at 360 px; no horizontal scrolling; wrapping for long names. White/light theme independent of application.
- PDF A4 portrait print CSS avoids splitting ordinary day blocks where possible, avoids splitting rows, and uses compact print spacing. It may span multiple pages.

## Validation actually executed
- 447/447 Exam/EX tests (includes 14 new tests) using a local TypeScript transpile loader. Final post-CSS focused regression 113/113 (overlaps the 447; not additive); 14/14 new tests rerun after final CSS changes.
- Strict TypeScript typecheck of parent presentation domain passed. Syntax transpilation of 4 modified/new TS/TSX files passed. Full app typecheck/build not verified: `npm ci --offline --ignore-scripts` failed ENOTCACHED for @supabase/supabase-js. html2canvas runtime in full app therefore not executed here.
- Chromium mobile layout emulation 320, 360, 390, 430 CSS px, two fixtures each (schedule reconstructed from user's screenshot and long subject/six long teacher names): 8/8 without horizontal overflow or clipped text. This is viewport emulation, not physical-device or actual WhatsApp testing.
- Example HTML rendered in Chromium, PNG screenshot of standalone template 1080×4971 px (not the app's html2canvas download), PDF A4 2 pages, text extraction confirmed and page layouts inspected. Preview data reconstructed from screenshot, not queried from production; review before sharing. PDF text output tested via Chromium print pipeline, not every OS PDF dialog.
- Android/iOS/Samsung Internet/Safari, actual WhatsApp compression, full app export click and deployment remain UAT gates. No claim of universal device compatibility.

## Installation
Extract PATCH on EX-RC.3.8.7.6 (replace files), or use full source. Existing dependencies unchanged. `npm run lint`, `npm run build`, `npm run test:parent-export`, `npm run test:exam`, `npm run dev`. Deploy after UAT. No SQL migration. 

## Release gate
- Both regular and temporary class export on existing app, including guest access.
- Correct week/date, effective Badal teacher, room, mixed calendar activity, Friday, custom time, long team names.
- PNG opens on actual small Android and iPhone; WhatsApp photo and document modes; no cropping; one-day fallback for long schedules.
- Print/PDF workflow on actual browser/device; PDF readable/selectable, no note-only page.
- Existing operational PNG remains functional. No production mutation.
