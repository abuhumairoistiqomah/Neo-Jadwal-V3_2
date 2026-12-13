import assert from 'node:assert/strict';
import test from 'node:test';
import { buildBadalWorkloads, emptyBadalWorkload, isBadalTeachingSlot, projectBadalSlots } from '../domain/inval/badalWorkload';
import { buildEffectiveScheduleForDate } from '../domain/schedule/effectiveSchedule';
import type { ScheduleItem, LogIzinItem, KalenderAkademikItem } from '../domain/models';

const date = '2026-11-23';
const slot = (period: number, cls = '06 INTER 1 I', teacher = 'Guru A', day = 'Senin', subject = 'Math'): ScheduleItem => ({
  id: `${day}-${cls}-${period}-${teacher}`, kelas: cls, hari: day, jam_ke: period, mulai: '09:00', selesai: '09:45', mapel: subject,
  guru1: teacher, guru2: '', guru3: '', guru4: '', guru5: '', guru6: '', kelasgabung: 'Tidak',
});
const log = (period: number, cls: string, absent: string, substitute = ''): LogIzinItem => ({
  id: `${cls}-${period}-${absent}`, tanggal: date, jam_ke: period, kelas: cls, mapel: 'Math', guru_izin: absent, guru_pengganti: substitute, alasan: 'Izin',
});
const calendar = (cls: string, period: number): KalenderAkademikItem => ({
  id: `cal-${cls}-${period}`, tanggal_mulai: date, tanggal_selesai: date, nama_kegiatan: 'Kegiatan', tipe: 'Kegiatan Selain KBM Normal',
  cakupan: 'Kelas', kelas: cls, jp_mulai: period, jp_selesai: period, status: 'Aktif',
});
function load(schedules: ScheduleItem[], logs: LogIzinItem[] = [], kalenderAkademik: KalenderAkademikItem[] = []) {
  return buildBadalWorkloads(buildEffectiveScheduleForDate({ date, schedules, logs, kalenderAkademik }), date).teacherDailyLoads;
}

test('combined classes and repeated team assignment occupy one JP; Homeroom is excluded', () => {
  const result = load([slot(0, '06 INTER 1 I', 'Guru A', 'Senin', 'Homeroom'), slot(2), { ...slot(2, '06 INTER 2 A', ' guru a '), guru2: 'Guru A' }]).get('guru a')!;
  assert.equal(result.jpAsli, 1);
  assert.equal(result.jpEfektif, 1);
  assert.equal(isBadalTeachingSlot(0), false);
  assert.equal(isBadalTeachingSlot(7), false);
  assert.equal(isBadalTeachingSlot(2, 'Homeroom Session'), false);
});

test('six regular JP plus overlapping saved and proposed badal never becomes seven', () => {
  const result = load([...Array.from({length: 6}, (_, i) => slot(i + 1)), slot(3, '06 INTER 2 A', 'Guru B')], [log(3, '06 INTER 2 A', 'Guru B', 'Guru A')]).get('guru a')!;
  assert.equal(result.jpAsli, 6);
  assert.equal(result.jpBadal, 0);
  assert.equal(result.jpEfektif, 6);
  assert.equal(result.substituteSlots.size, 1);
  assert.equal(projectBadalSlots(result, date, [0, 3, 3, 6, 7]).size, 6);
});

test('saved badal in a free slot counts once for multiple combined rows', () => {
  const result = load([slot(2), slot(3, '06 INTER 1 I', 'Guru B'), slot(3, '06 INTER 2 A', 'Guru B')], [log(3, '06 INTER 1 I', 'Guru B', 'Guru A'), log(3, '06 INTER 2 A', 'Guru B', 'Guru A')]).get('guru a')!;
  assert.equal(result.jpBadal, 1);
  assert.equal(result.jpEfektif, 2);
  assert.equal(projectBadalSlots(result, date, [0, 3, 4, 4]).size, 3);
});

test('leave on free JP never subtracts workload; combined class retains active remaining teaching', () => {
  const result = load([slot(2), slot(2, '06 INTER 2 A')], [log(2, '06 INTER 1 I', 'Guru A'), log(5, '06 INTER 1 I', 'Guru A')]).get('guru a')!;
  assert.equal(result.jpIzin, 0);
  assert.equal(result.jpEfektif, 1);
  const allAbsent = load([slot(2)], [log(2, '06 INTER 1 I', 'Guru A')]).get('guru a')!;
  assert.equal(allAbsent.jpIzin, 1);
  assert.equal(allAbsent.jpEfektif, 0);
});

test('calendar cancellation removes the class and its badal without subtracting leave twice', () => {
  const result = load([slot(2)], [log(2, '06 INTER 1 I', 'Guru A', 'Guru B')], [calendar('06 INTER 1 I', 2)]);
  assert.equal(result.get('guru a')!.jpKalender, 1);
  assert.equal(result.get('guru a')!.jpIzin, 0);
  assert.equal(result.get('guru a')!.jpEfektif, 0);
  assert.equal(result.get('guru b')?.jpEfektif ?? 0, 0);
});

test('weekly distinct date+JP; JP0 only substitute and projection both zero', () => {
  const schedules = [slot(2), slot(2, '06 INTER 1 I', 'Guru A', 'Selasa'), slot(0, '06 INTER 2 A', 'Guru B', 'Senin', 'Homeroom')];
  const logs = [log(0, '06 INTER 2 A', 'Guru B', 'Guru C')];
  const rows = [date, '2026-11-24'].flatMap(d => buildEffectiveScheduleForDate({ date: d, schedules, logs }));
  const result = buildBadalWorkloads(rows, date);
  assert.equal(result.teacherDailyLoads.get('guru a')!.jpEfektif, 1);
  assert.equal(result.teacherWeeklyLoads.get('guru a')!.jpEfektif, 2);
  assert.equal(projectBadalSlots(result.teacherWeeklyLoads.get('guru a')!, date, [0, 2, 4]).size, 3);
  assert.equal(result.teacherDailyLoads.get('guru c')?.jpEfektif ?? 0, 0);
  assert.equal(projectBadalSlots(emptyBadalWorkload(), date, [0]).size, 0);
});
