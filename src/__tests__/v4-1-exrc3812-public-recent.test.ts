import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PUBLIC_RECENT_DAYS, olderHistoryStart, recentHistoryStart } from '../domain/schedule/publicHistory';
import { teacherWeekDays } from '../domain/schedule/teacherWeeklyView';
import { SupabasePublicScheduleRepository } from '../infrastructure/repositories/supabasePublicScheduleRepository';

const source = (path: string) => readFileSync(path, 'utf8').replace(/\r\n/g, '\n');
const rows = { teachers: [], classes: [], rooms: [], scheduleMaster: [], scheduleTeachers: [], scheduleIncidentals: [], incidentalTeacherOverrides: [], academicEvents: [], coverageSlots: [], learningTasks: [], taskResources: [], normalTeachingBlocks: [] };
type Client = ReturnType<NonNullable<ConstructorParameters<typeof SupabasePublicScheduleRepository>[0]>>;

test('opening window crosses month and year boundaries', () => {
  assert.equal(PUBLIC_RECENT_DAYS, 14);
  assert.equal(recentHistoryStart('2027-01-05'), '2026-12-22');
  assert.equal(recentHistoryStart('2028-03-10'), '2028-02-25');
});

test('this week and the week before never need a second load, on any weekday', () => {
  for (let day = 1; day <= 28; day++) {
    const today = `2027-02-${String(day).padStart(2, '0')}`, from = recentHistoryStart(today);
    for (const offset of [0, -1]) assert.equal(olderHistoryStart(teacherWeekDays(today, offset)[0].dateStr, from), null, `${today} ${offset}`);
  }
});

test('an older date asks for an earlier start; loaded, unlimited and half-typed dates do not', () => {
  assert.equal(olderHistoryStart('2026-11-30', '2026-12-10'), '2026-11-02');
  assert.equal(olderHistoryStart('2026-12-10', '2026-12-10'), null);
  assert.equal(olderHistoryStart('2027-06-01', '2026-12-10'), null);
  assert.equal(olderHistoryStart('2020-01-01', null), null);
  for (const typing of ['0002-12-01', '0020-12-01', '0202-12-01']) assert.equal(olderHistoryStart(typing, '2026-12-10'), null);
  // After loading, the same date is covered: no repeated request.
  assert.equal(olderHistoryStart('2026-11-30', olderHistoryStart('2026-11-30', '2026-12-10')), null);
});

test('repository sends the start date, or null for every date', async () => {
  const calls: unknown[] = [];
  const repo = new SupabasePublicScheduleRepository(() => ({ rpc: async (name: string, args: unknown) => { calls.push([name, args]); return { data: { version: null, snapshot: rows }, error: null }; } } as unknown as Client));
  await repo.loadVersionedPublicState({ force: true, from: '2026-12-10' });
  await repo.loadVersionedPublicState({ force: true });
  assert.deepEqual(calls, [
    ['ejadwal_public_schedule_versioned_snapshot_v2', { p_from: '2026-12-10' }],
    ['ejadwal_public_schedule_versioned_snapshot_v2', { p_from: null }],
  ]);
});

test('each date-based visitor page reports its earliest visible date; older data is never shown half-loaded', () => {
  const app = source('src/App.tsx');
  assert.equal(app.split('onShowDate={showScheduleDate}').length - 1, 4);
  for (const [file, date] of [['Dashboard', 'selectedDate'], ['JadwalLengkap', 'weekDays[0].dateStr'], ['JadwalKelas', 'effectiveWeekReference'], ['JadwalRuangan', 'weekDays[0].dateStr']]) {
    assert.ok(source(`src/components/${file}.tsx`).includes(`useLayoutEffect(() => { onShowDate?.(${date}); }`), file);
  }
  assert.match(app, /<div className=\{historyLoading \? "hidden" : "space-y-5"\}>/);
  // An even older date asked for during a load gets its own load when that one ends.
  assert.match(app, /if \(historyLoading\) void refreshPublicSupabase\(false, true\); \}, \[historyLoading, loadedFrom\]\);/);
  // Both Dashboard date fields wait for typing to stop before an older date hides the page.
  const dashboard = source('src/components/Dashboard.tsx');
  assert.equal(dashboard.split('value={typedDate ?? selectedDate}').length - 1, 2);
  assert.equal(dashboard.split('if (e.target.value) chooseDate(e.target.value);').length - 1, 2);
  assert.match(dashboard, /if \(!typedDate \|\| typedDate < "2000-01-01"\) return;/);
  assert.match(app, /loadedFrom=\{loadedFrom\}/);
  // Staff reads and the old-database fallback contain every date.
  assert.match(app, /from: string \| null = null\) => \{\n    setSnapshotLoaded\(true\);\n    setLoadedFrom\(from\);/);
  assert.match(app, /applySupabaseSnapshot\(snapshot, versioned \? from : null\)/);
  // A failed older load returns to the light opening window on the next try.
  assert.match(app, /setSnapshotLoaded\(false\);\n    setLoadedFrom\(null\);\n    setHistoryFrom\(null\);/);
});

test('migration changes functions only, keeps the public allowlist, and has an exact undo', () => {
  const sql = source('supabase/migrations/202612240001_v4_1_exrc3812_public_schedule_recent.sql');
  const undo = source('SQL_ROLLBACK_PUBLIC_SCHEDULE_RECENT.sql');
  const previous = source('supabase/migrations/202612120002_v4_1_exrc387_temporary_classes.sql');
  const body = (text: string) => text.slice(text.indexOf('create or replace function public.ejadwal_public_schedule_scope_v5('), text.indexOf('$$;', text.indexOf('declare result jsonb;')));
  assert.doesNotMatch(sql, /^\s*(alter|create|drop|truncate) table|^\s*(insert into|update|delete from) /im);
  assert.doesNotMatch(sql, /drop function/i);
  assert.equal(body(undo), body(previous));
  assert.match(undo, /drop function if exists public\.ejadwal_public_schedule_versioned_snapshot_v2\(date\)/);
  // Same columns as before: only filters differ.
  const columns = (text: string) => body(text).split('\n').filter(line => /^\s*(select|case|\w+ as )/.test(line) && !/ from public\.| from master| from incidentals/.test(line));
  assert.deepEqual(columns(sql), columns(previous));
  assert.match(sql, /where status is distinct from 'INACTIVE'/);
  assert.match(sql, /grant execute on function public\.ejadwal_public_schedule_versioned_snapshot_v2\(date\) to anon, authenticated, service_role/);
});
