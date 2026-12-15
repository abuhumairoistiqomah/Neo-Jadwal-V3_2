# NEO JADWAL V4.1 — EX-RC.3.8.10.6
## Smart Broadcast Clipboard Recovery

Baseline: EX-RC.3.8.10.5 Full Source. This release implements the approved clipboard recovery, not the previously deferred PDF generator replacement.

### Changes
- Both teacher/guest one-tap sharing and admin PDF + BC sharing initiate copying the exact rendered BC before invoking native sharing, in the same user gesture. The existing `files: [file], text: caption` payload remains unchanged. Clipboard completion is not awaited before sharing, to preserve transient user activation.
- The copy result is independent from native share status. A successful copy is shown only when the Clipboard API resolves or the synchronous legacy fallback returns true. No automatic reattempt outside the original gesture after an asynchronous denial.
- If copying is denied, the teacher can return to the timetable and use Salin ulang BC or select the visible read-only text manually. This recovery UI is conditional; the normal teacher view still has only the original Share button. Admin retains the existing Salin BC button.
- Clipboard feedback is scoped to the exact schedule, filename, BC ID, rendered text and revision; older attempts do not update the status of newer attempts. BC activity is checked at the start of the action.
- The previous download + WhatsApp text fallback remains and also attempts clipboard backup. No claim is made that WhatsApp uploaded the file or accepted the caption.
- No changes to PDF generation, calendar colors, leave submission, database, permissions, Badal, or scheduling logic. No new dependencies or migrations. Existing package version retained; release identification is by the archive and these notes.

### Installation
Extract PATCH into the EX-RC.3.8.10.5 project root, replacing matching files. Existing node_modules can be retained. Run `npm run lint`, `npm run build`, `npm run test:broadcast`, `npm run test:exam`, then deploy. No SQL changes.

### Validation in current environment
- Exam/EX suite: 506/506 passed via Node 22 experimental TS strip-types and local extension resolution (not npm/tsx).
- Broadcast focused suite: 46/46 passed (overlaps Exam/EX), including 8 new tests covering synchronous initiation, async denial, legacy fallback/cleanup, same-gesture integration source contract, manual recovery, and state scoping.
- Strict TypeScript check of browser clipboard helper passed; TS/TSX transpile diagnostics for three changed TS files passed.
- Full app build/lint and browser integration not verified: `npm ci --offline --ignore-scripts` failed ENOTCACHED for @supabase/supabase-js. Physical Android/iOS/WhatsApp testing not performed.
- Clipboard write may be rejected or interrupted by switching apps, and recipients may discard shared text. Native share cannot guarantee caption delivery. If caption is already present, do not paste it a second time. If missing and clipboard is unavailable, return to the timetable and manually copy BC. Always verify the correct class and caption before sending.

### Changed files
- src/components/ScheduleBroadcastPanel.tsx
- src/infrastructure/browser/broadcastClipboard.ts
- src/__tests__/v4-1-exrc38106-clipboard.test.ts
- package.json (test scripts only)
- This release note

### UAT
1. Android and iOS: open class with an active BC, tap Share, select WhatsApp, check PDF and caption. If caption is absent, paste and verify the text. Send only after confirmation.
2. Laptop: confirm existing PDF + BC sharing still works without duplicating the caption.
3. Deny clipboard permission: verify the share still opens and recovery appears on return. Test manual retry and manual text selection.
4. Select a different class/date or BC: verify rendered text changes and no previous copy-status is shown.
5. Expired/inactive BC: verify no sharing/copy from the disabled button. Test existing non-native download/WA fallback.
