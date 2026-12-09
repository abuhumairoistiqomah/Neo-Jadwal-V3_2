import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import {
  isoWeekday, restrictionsOverlap, previewBulkRestrictions, validateBulkDraft,
  filterBulkTeachers, teacherLevels, summarizeBulkBatches,
  type ExistingRestriction, type RestrictionWindow,
} from '../domain/substituteConstraintBulk.ts';
import {
  selectManagementCategoryTeacherRows, sortTeacherActivityRows, buildTeacherAnalyticsCsv,
  type ManagementTeacherAnalyticsRow, type ManagementTeacherCategoryActivity,
} from '../domain/managementAnalytics.ts';

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');
const win = (patch: Partial<RestrictionWindow>): RestrictionWindow => ({
  constraint_type: 'DATE', specific_date: '2026-12-10', day_of_week: null, valid_from: null, valid_until: null,
  period_start: 0, period_end: 6, ...patch,
});
const rule = (id: string, teacher: string, patch: Partial<ExistingRestriction> = {}): ExistingRestriction => ({
  ...win({}), id, teacher_id: teacher, reason: 'lama', is_active: true, deleted_at: null, ...patch,
});

test('HF10: ISO weekday is timezone-independent (2026-12-10 is Thursday = 4)', () => {
  assert.equal(isoWeekday('2026-12-10'), 4);
  assert.equal(isoWeekday('2026-12-13'), 7);
});

test('HF10: overlap rule mirrors SQL ejadwal_substitute_rules_overlap_v1', () => {
  assert.equal(restrictionsOverlap(win({ period_start: 0, period_end: 4 }), win({ period_start: 2, period_end: 3 })), true);
  assert.equal(restrictionsOverlap(win({ period_start: 0, period_end: 4 }), win({ period_start: 5, period_end: 6 })), false, 'JP ranges do not touch');
  assert.equal(restrictionsOverlap(win({}), win({ specific_date: '2026-12-11' })), false);
  const weeklyThu = win({ constraint_type: 'WEEKLY', specific_date: null, day_of_week: 4, valid_from: '2026-12-01', valid_until: '2026-12-31' });
  assert.equal(restrictionsOverlap(win({}), weeklyThu), true);
  assert.equal(restrictionsOverlap(weeklyThu, win({})), true, 'symmetric');
  assert.equal(restrictionsOverlap(win({ specific_date: '2027-01-07' }), weeklyThu), false, 'outside validity');
  assert.equal(restrictionsOverlap(win({ specific_date: '2026-12-11' }), weeklyThu), false, 'different weekday');
  const everyDay = win({ constraint_type: 'WEEKLY', specific_date: null, day_of_week: null });
  assert.equal(restrictionsOverlap(everyDay, win({ constraint_type: 'WEEKLY', specific_date: null, day_of_week: 2 })), true);
  assert.equal(restrictionsOverlap(
    win({ constraint_type: 'WEEKLY', specific_date: null, day_of_week: 1, valid_from: '2026-01-01', valid_until: '2026-06-30' }),
    win({ constraint_type: 'WEEKLY', specific_date: null, day_of_week: 1, valid_from: '2026-07-01' })), false, 'disjoint validity');
});

test('HF10: preview lists only active, non-deleted conflicts per selected teacher', () => {
  const teachers = [{ id: 'a', full_name: 'Budi' }, { id: 'b', full_name: 'Aisyah' }, { id: 'c', full_name: 'Citra' }];
  const existing = [
    rule('r1', 'a', { period_start: 2, period_end: 3 }),
    rule('r2', 'b', { is_active: false }),
    rule('r3', 'c', { deleted_at: '2026-11-01T00:00:00Z' }),
  ];
  const preview = previewBulkRestrictions(['a', 'b', 'c', 'a'], teachers, existing,
    { kind: 'DATE', specificDate: '2026-12-10', periodStart: 0, periodEnd: 4, reason: 'Outing' });
  assert.deepEqual(preview.map((row) => [row.teacherName, row.conflicts.map((c) => c.id)]),
    [['Aisyah', []], ['Budi', ['r1']], ['Citra', []]], 'deduplicated, sorted, inactive/deleted ignored');
});

test('HF10: draft validation mirrors the single form', () => {
  const base = { kind: 'DATE' as const, specificDate: '2026-12-10', periodStart: 0, periodEnd: 6, reason: 'Outing' };
  assert.equal(validateBulkDraft(base, 2), null);
  assert.match(validateBulkDraft(base, 0) || '', /minimal satu guru/);
  assert.match(validateBulkDraft({ ...base, reason: '  ' }, 1) || '', /Alasan/);
  assert.match(validateBulkDraft({ ...base, periodStart: 4, periodEnd: 1 }, 1) || '', /JP Selesai/);
  assert.match(validateBulkDraft({ ...base, specificDate: '' }, 1) || '', /Tanggal wajib/);
});

test('HF10: checklist filters by name, gender, jenjang and rumpun', () => {
  const teachers = [
    { id: '1', full_name: 'Ahmad', gender: 'IKHWAN', levels_text: 'SMP, SMA', subject_cluster: 'MIPA' },
    { id: '2', full_name: 'Aminah', gender: 'AKHWAT', levels_text: 'SD', subject_cluster: 'Diniyah' },
    { id: '3', full_name: 'Bilal', gender: 'IKHWAN', levels_text: 'SMP-SMA', subject_cluster: 'Diniyah' },
  ];
  assert.deepEqual(teacherLevels(teachers[2]), ['SMP', 'SMA']);
  const ids = (filter: Parameters<typeof filterBulkTeachers>[1]) => filterBulkTeachers(teachers, filter).map((t) => t.id);
  assert.deepEqual(ids({ query: 'ah', gender: 'ALL', level: 'ALL', cluster: 'ALL' }), ['1', '2']);
  assert.deepEqual(ids({ query: '', gender: 'IKHWAN', level: 'SMA', cluster: 'ALL' }), ['1', '3']);
  assert.deepEqual(ids({ query: '', gender: 'ALL', level: 'ALL', cluster: 'Diniyah' }), ['2', '3']);
});

test('HF10: batches summarize active/total and ignore soft-deleted rows', () => {
  const rows = [
    { ...rule('1', 'a'), batch_id: 'B1', reason: 'Outing' },
    { ...rule('2', 'b', { is_active: false }), batch_id: 'B1', reason: 'Outing' },
    { ...rule('3', 'c', { deleted_at: 'x' }), batch_id: 'B1', reason: 'Outing' },
    { ...rule('4', 'd'), batch_id: null },
  ];
  assert.deepEqual(summarizeBulkBatches(rows).map((b) => [b.batchId, b.active, b.total]), [['B1', 1, 2]]);
});

test('HF10: UI wires tabs, Lewati/Timpa/Batal and Nonaktifkan Semua', () => {
  const admin = read('components/SubstituteConstraintAdmin.tsx');
  const bulk = read('components/SubstituteConstraintBulkEditor.tsx');
  const repo = read('infrastructure/repositories/operationalRulesRepository.ts');
  assert.match(admin, /role="tablist"/);
  assert.match(admin, /"Input Individu"/);
  assert.match(admin, /"Input Massal"/);
  assert.match(admin, /<SubstituteConstraintBulkEditor/);
  assert.match(admin, /Nonaktifkan Semua/);
  assert.match(admin, /repository\.deactivateSubstituteBatch\(/);
  assert.match(admin, /setInputTab\("INDIVIDU"\)/, 'Edit from the list returns to the individual tab');
  assert.match(bulk, /submit\("SKIP"\)/);
  assert.match(bulk, /submit\("OVERWRITE"\)/);
  assert.match(bulk, /submit\("STRICT"\)/);
  assert.match(bulk, />Batal</);
  assert.match(bulk, /Pilih semua hasil filter/);
  assert.match(repo, /ejadwal_bulk_save_substitute_constraints_v1/);
  assert.match(repo, /ejadwal_deactivate_substitute_batch_v1/);
  assert.match(repo, /levels_text,subject_cluster/);
});

test('HF10: migration is transactional, staff-only and reuses the audited deactivate path', () => {
  const sql = read('../supabase/migrations/202611280001_v3_20_rc1_7_1_hf10_bulk_substitute_constraints.sql');
  assert.match(sql, /add column if not exists batch_id uuid/);
  assert.match(sql, /current_user_is_staff\(\)/);
  assert.match(sql, /'STRICT', 'SKIP', 'OVERWRITE'/);
  assert.match(sql, /ejadwal_change_substitute_constraint_v319\(v_rule_id, 'DEACTIVATE'/);
  assert.match(sql, /grant execute on function public\.ejadwal_bulk_save_substitute_constraints_v1/);
  assert.doesNotMatch(sql, /to anon/);
});

test('HF10: Persentase JP Mengajar (Non Tugas Sekolah) ignores only SCHOOL_DUTY and the filter', () => {
  const teacher = (teacherId: string, effectiveTeachingJp: number) => ({ teacherId, teacherName: `Guru ${teacherId}`, effectiveTeachingJp } as ManagementTeacherAnalyticsRow);
  const activity: ManagementTeacherCategoryActivity[] = [
    { teacherId: 'A', category: 'ALL', teachingJp: 2, otherJp: 0, days: 1 },
    { teacherId: 'A', category: 'SCHOOL_DUTY', teachingJp: 2, otherJp: 0, days: 1 },
    { teacherId: 'B', category: 'ALL', teachingJp: 10, otherJp: 0, days: 3 },
    { teacherId: 'B', category: 'SCHOOL_DUTY', teachingJp: 2, otherJp: 0, days: 1 },
    { teacherId: 'B', category: 'PERSONAL', teachingJp: 6, otherJp: 0, days: 1 },
    { teacherId: 'B', category: 'UNCLASSIFIED', teachingJp: 2, otherJp: 0, days: 1 },
  ];
  const teachers = [teacher('A', 98), teacher('B', 90), teacher('C', 0)];
  for (const filter of ['ALL', 'PERSONAL'] as const) {
    const rows = selectManagementCategoryTeacherRows(teachers, activity, filter);
    const byId = new Map(rows.map((row) => [row.teacherId, row]));
    if (filter === 'ALL') assert.equal(byId.get('A')?.nonSchoolDutyTeachingSharePct, 100, '98 JP + 2 JP Tugas Sekolah stays 100%');
    // 90 ÷ (90 + Pribadi 6 + Belum Dikategorikan 2) — same value whatever the filter.
    assert.equal(Number(byId.get('B')?.nonSchoolDutyTeachingSharePct?.toFixed(1)), 91.8);
  }
  const all = selectManagementCategoryTeacherRows(teachers, activity, 'ALL');
  assert.equal(all.find((row) => row.teacherId === 'A')?.teachingSharePct, 98, 'old column unchanged');
  assert.equal(all.find((row) => row.teacherId === 'C')?.nonSchoolDutyTeachingSharePct, null, 'zero denominator is unavailable, not 0%');
  assert.deepEqual(sortTeacherActivityRows(all, 'nonSchoolDutyTeachingSharePct', 'desc').map((row) => row.teacherId), ['A', 'B', 'C']);
  const csv = buildTeacherAnalyticsCsv(all);
  assert.match(csv.split('\n')[0], /"Persentase JP Mengajar \(Non Tugas Sekolah\)"/);
  const component = read('components/ManagementAnalytics.tsx');
  assert.match(component, /sortableHeading\('Persentase JP Mengajar \(Non Tugas Sekolah\)','nonSchoolDutyTeachingSharePct'/);
  assert.match(component, /colSpan=\{12\}/);
});

test('HF10: sidebar labels wrap instead of truncating', () => {
  const app = read('App.tsx');
  assert.doesNotMatch(app, /<span className="truncate" lang=\{language\}/);
  assert.equal((app.match(/min-w-0 whitespace-normal break-words leading-snug/g) ?? []).length, 2);
});
