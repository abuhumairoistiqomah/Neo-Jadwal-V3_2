# NEO JADWAL V4.1 — EX-RC.3.5.1
Baseline EX-RC.3.5. Targeted SQL-only cancellation timeout hotfix.

## Finding
The previous batch RPC invoked the full-day timing-overlay validation inside each ROOM_CLEAR iteration. For a pure cancellation of N rooms that is N assertions, now one final assertion after all actions. The actual production timeout cause and elapsed time have not been measured; lock waits and other per-operation work may also contribute.

## Changes
- Defer only the ROOM_CLEAR assertion to the end of the same atomic transaction. Existing per-step maintenance/swap validations, event row lock, permissions, audit, revision, leave retention and Badal soft archive are unchanged. No table/index/role-wide timeout changes or new business restrictions.
- No application component or RPC payload change. Existing RC3.5 frontend is compatible: apply SQL from a separate tab, then retry the existing draft. Do not reload unnecessarily. If revision is stale, verify latest data before retrying.
- Mixed batches still run the existing validation on SLOT_SAVE, SESSION_SAVE and SLOT_SWAP; this hotfix does not guarantee all large mixed batches finish under the current statement timeout.

## Installation
Apply EX-RC.3.5.1-01-Migration.sql after RC3.5, then the read-only 02 verifier (all true). SQL 03 is STAGING ONLY; includes previous cancellation rollback fixture and a 42-room/3-session split fixture with 11-room and full-day cancellation and elapsed time notices. No production smoke run. Full source bundles provided for recordkeeping; no frontend deployment required.

## Validation
Offline V4: 336/336 (2 new static SQL contract tests); CSV regression: 6/6. PostgreSQL runtime and latency not verified (no local server). Existing frontend source unchanged. No full project build run for this SQL-only hotfix. Verify on staging, then retry on production after backup/approval.
