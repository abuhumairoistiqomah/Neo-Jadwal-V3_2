# NEO JADWAL V4.1 — EX03B.1
Session-time correction; baseline EX03B (original or reupload).

## Behavior
- Session time changes no longer require cancellation of pending/approved exam leave. Leave remains attached to the same event/date/session code and status.
- The editor shows a warning on every actual change to an existing session's time (even when no leave exists), then requires confirmation before sending a boolean acknowledgement. The existing published-event cross-context review checkbox remains mandatory.
- The server requires that acknowledgement if the changed session has active exam leave; other RPC logic is unchanged, including staff-only authorization, event revision lock, overlap checks, audit, and archive protections. No automatic notification or new cross-context conflict detection is added.
- No new tables, RPC signatures, dependencies or polling. No leave records are modified by the session save branch.

## Install
Back up database and source. Apply EX03B.1 migration after EX03B, then run read-only verifier. Install the matching source or extract PATCH into EX03B source root. Old source can still edit sessions without active leave but cannot acknowledge changes to sessions with active leave. Optional rollback restores the previous blocking rule, not the previous saved session times.

## Verification
Offline 109/109 V4 targeted tests PASS (four new tests). TypeScript 5.8.3 strict check of EX03B tests and imported domain passed; editor TSX transpilation has zero diagnostics. SQL assertions are source-contract checks, not a live PostgreSQL run. Full project typecheck, React runtime, Vite build and migration execution are unverified (project dependencies/database unavailable). Test on staging before production.

## UAT
1. Run SQL 01 and 02, expect PASS.
2. On a published exam with approved or pending leave, edit an existing session to a valid nonoverlapping time; review checkbox, warning and confirmation; save.
3. Reload: verify all rooms use the new time and leave remains attached, including approved status and waiting Badal.
4. Cancel confirmation; verify no change. Test an overlapping time (blocked) and archive of a session with leave (blocked).
5. npm.cmd run lint; npm.cmd run test:exam; npm.cmd test; npm.cmd run build.
