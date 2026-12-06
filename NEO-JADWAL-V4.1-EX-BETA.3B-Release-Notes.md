# NEO JADWAL V4.1 — EX-BETA.3B
Unified Leave Workflow via WhatsApp — staging candidate, baseline EX-BETA.3A.2.

## Changes
- Guest/teacher and EXAM_COMMITTEE use one WA submit button. The request is stored as PENDING before same-tab WhatsApp navigation. Actual message send cannot be detected. If WhatsApp fails or is closed, the pending page offers a follow-up link, without writing a new record. A concurrent duplicate receipt sends a generic follow-up, not an unsaved draft.
- Admin/Wakasek retains direct entry in Ajukan Izin (Ujian), no WA required; existing approval/edit/archive and Badal paths are preserved.
- One active PENDING per teacher ID and event, across dates, enforced under event row lock and trigger on new pending/edit transitions. Existing legacy duplicates are NOT modified; verifier lists them. A previous unresolved pending must be decided even across dates. Staff can still add non-overlapping sessions after approval; public form closes the approved date. Rejected rows retained, new attempt creates a new row. Rejection banner persists until later approval or midnight Asia/Jakarta, including during retry pending. Pending/approved records do not expire simply because midnight passed.
- Public status RPC returns only status, request date and previousRejected; WA receipt adds reused. No reason, note, phone, record ID, login requirement or new token. Anyone who knows/selects a teacher can see these minimal fields and initiate a pending request; identity and actual WA receipt remain management's manual verification. No automatic approval or rejection. Existing rules concerning Pending in candidate availability remain unchanged.
- Status refreshes on page entry, date/teacher change, return/focus/pageshow, refresh and Periksa Status. No new polling. Management list receives committed entries on reload/focus, not push realtime. Existing event timestamp bumped only on new request, not duplicate; directory/list caches refresh using current mechanism. Selected date is remembered per event in sessionStorage (not an identity token). WA message contains selected teacher name and form details, no WhatsApp contact scraping.
- SQL changes: one partial nonunique lookup index, one trigger, private submit core, new public WA submit/status RPCs, existing direct submit changed to staff-only. No new table, no history rewrite, no normal-mode changes, no new dependencies. Template v0.3 unchanged.

## Install (staging first)
1. Backup; verify EX-BETA.3A.2 migrations already applied.
2. Apply `202612070001_v4_1_exbeta3b_unified_leave.sql` as postgres. Deploy matching frontend together: old guest frontend's direct RPC will be denied after SQL update.
3. Run `SQL_VERIFY_V4_1_EXBETA3B.sql`; review any legacy duplicates (do not delete history).
4. Run `SQL_SMOKE_V4_1_EXBETA3B.sql` ONLY on staging; fixture simulates decisions, rollback. It does not exercise actual staff JWT/approval RPC, browser or multi-connection concurrency.
5. Apply PATCH over 3A.2 or use full source; npm ci, npm run lint, npm run test:exam, npm test, npm run build. UAT both roles, refresh, midnight, rejection retry, two-device submission and WA on mobile and desktop. Do not deploy until database and browser checks pass.

## Validation
- Offline TS transpile syntax: 386 files, 0 errors. All V4 tests 269/269, including 11 new pure/contract tests. Strict domain typecheck passed. Test runner rewritten only in temporary directory to resolve explicit .ts imports.
- Full TypeScript lint and Vite build attempted; blocked by absent React/Supabase/Node types and Vite dependencies. PostgreSQL migration/verifier/smoke not executed here; no PostgreSQL server installed. No live mutation, production or latency/egress benchmark. Database concurrent behavior, RLS via actual JWT and WA navigation need staging UAT.
- New status read is scoped to chosen teacher/event/date; no polling; extra status request on relevant refresh. New submission bumps event revision, so simultaneous management edit may request reload. A public requester can spoof a teacher selection: manual WA verification remains the chosen tradeoff. No automated rollback of live submissions supplied to avoid undoing history.
