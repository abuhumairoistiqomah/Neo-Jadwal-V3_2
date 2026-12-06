# NEO JADWAL V4.1 — EX06.5
## Controlling workload and session-aware teacher selection
Baseline: EX06.4. Frontend-only release; no SQL migration or new dependency.

- Select session first, then search active teachers. Reuse the existing SearchableSelect component with disabled options visible in red, including search results, without changing other dropdowns.
- Show effective invigilation count for selected date and full period, period minutes, gender, and active controlling duties on selected date. Counts are assigned workload, not actual attendance. Full period includes future assignments already entered.
- Available teachers first, sorted by period supervision count, period minutes, selected-date supervision count, selected-date controlling count, then name and ID. Disabled teachers remain below. Reasons: leave (Pending/Approved or approved full-day regular leave), supervising (including effective Badal), existing controlling duty, unavailable/unknown state. Other sessions do not block selection. Changing session clears teacher choice. An existing controlling assignment can retain its own teacher on edit only if no independent conflict exists. Save is guarded against disabled selections; existing server conflict and version checks still apply. Committee urgency is not a controlling restriction; it remains a Badal rule.
- Reuse control-day and Badal-day RPCs in parallel on page/date/event/reload; reject mismatched revisions, sessions or teacher IDs instead of displaying fictitious zero workload. No per-keystroke or per-session requests; one extra scoped read per load relative to EX06.4. Existing Badal payload includes current-day slots and review flags, so payload/latency is not zero. No benchmark performed. Regular master KBM and partial JP leave remain review warnings, not conclusive blockers.
- Existing archive, edit, write authorization and SQL server validations unchanged. No production database changes.

### Verification
198/198 targeted V4 offline tests passed with global TypeScript transpile loader (6 new). TypeScript 5.8.3 strict domain typecheck passed. Syntax transpilation of changed TS/TSX files produced no diagnostics. Full project typecheck attempted but npm dependencies/types unavailable; full build, real React browser interactions and Supabase runtime not verified. Test with an active event and both add/edit cases before deployment.

### Installation
Extract PATCH over EX06.4 or use matching Full Source. No SQL. Run npm.cmd run lint, npm.cmd run test:exam, npm.cmd run build and npm.cmd run dev.
