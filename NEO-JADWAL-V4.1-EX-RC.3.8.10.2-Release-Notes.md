# EX-RC.3.8.10.2 — One-Tap Parent Broadcast
Baseline: EX-RC.3.8.10.1 (personal/shareable archives).

- Staff (existing ADMIN/WAKASEK mode): parent export panel closed by default, toggled with a single button, reset on class/role change. Date selector, PNG/PDF, BC preview, selection and fallback remain inside. BC Generator at bottom unchanged.
- Non-admin (including guest): one Share BC ke Orang Tua button; no preview, date selector, refresh, or separate export buttons on Jadwal Kelas, including temporary classes. The operational class PNG button is now staff-only on this page; other schedule pages unchanged.
- Public mode uses the entire displayed effective week (temporary classes limited to their active dates). Latest updated eligible BC wins if multiple are active; staff can still choose. Existing WIB expiry and refresh policy retained; validity checked again on click. PNG prepared before click, tied to schedule content and file name.
- Native file+text share opens OS share sheet; user selects WhatsApp/group and confirms send. Website cannot force WhatsApp as native share target or guarantee caption. Unsupported device fallback starts PNG download and opens WhatsApp with encoded BC text; manual attachment required. Native failure (not cancel) allows fallback on next click. No new API or dependency.
- No database migration or production mutation. Existing EX-RC.3.8.10 SQL remains required.

## Validation
Transpiled all TS/TSX files with TypeScript transpileModule (0 syntax/transpile diagnostics). Offline Node runner executed 472/472 test:exam cases including 6 new source-contract/domain tests; focused BC/parent export 32/32 (subset). Tests do not exercise real React rendering or WhatsApp. Full lint/build and native Android/iOS/desktop share UAT not executed (npm dependencies unavailable in container). Run npm run lint, npm run build, npm run test:broadcast, npm run dev on installed project.
