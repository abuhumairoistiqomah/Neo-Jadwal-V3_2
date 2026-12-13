import type { ScheduleItem } from '../models';
import { normalizeImportKey } from '../scheduleImport';
import { parseScheduleClassMode } from './classMode';
import { teacherNames, slotKey, sessionRows } from './datedTeacherSwap';
import { timeForInput } from './datedTimeOverride';
import { dateSlotKey, withTeam, type Draft } from './weeklyMultiEdit';

const sameSlot = (a: ScheduleItem, b: ScheduleItem) =>
  !!timeForInput(a.mulai) && !!timeForInput(a.selesai) && timeForInput(a.mulai) < timeForInput(a.selesai) &&
  normalizeImportKey(a.hari) === normalizeImportKey(b.hari) && Number(a.jam_ke) === Number(b.jam_ke) &&
  timeForInput(a.mulai) === timeForInput(b.mulai) && timeForInput(a.selesai) === timeForInput(b.selesai);

/** Merge, unlike swap, joins a complete teaching session without moving its teacher away. */
export function findMergeTargets(source: ScheduleItem[], rows: ScheduleItem[], names: string[]): ScheduleItem[][] {
  if (!source.length || source.some(r => !r.kelas || parseScheduleClassMode(r.kelasgabung) === 'ALTERNATING')) return [];
  const excluded = new Set(source.map(slotKey));
  const aliases = new Set(names.map(normalizeImportKey).filter(Boolean));
  const result = new Map<string, ScheduleItem[]>();
  for (const row of rows) {
    if (excluded.has(slotKey(row)) || !source.every(s => sameSlot(s,row)) || !row.mapel.trim() ||
        parseScheduleClassMode(row.kelasgabung) === 'ALTERNATING' || !teacherNames(row).some(n => aliases.has(normalizeImportKey(n)))) continue;
    const group = sessionRows(row, rows);
    if (!group.length || group.some(r => excluded.has(slotKey(r)) || !sameSlot(row,r))) continue;
    result.set(group.map(slotKey).sort().join(';'), group);
  }
  return [...result.values()];
}

export function mergeDatedDraft(draft: Draft, date: string, source: ScheduleItem[], target: ScheduleItem[], reasonFor: (row: ScheduleItem) => string): Draft {
  const seed = target[0];
  if (!seed || !source.length || !seed.mapel.trim() ||
      [...source,...target].some(r => !r.kelas || !sameSlot(seed,r) || parseScheduleClassMode(r.kelasgabung) === 'ALTERNATING') ||
      new Set([...source,...target].map(slotKey)).size !== source.length+target.length ||
      target.some(r => !sessionRows(seed,[r]).length)) throw Error('Sesi gabung harus berbeda kelas, pada hari, JP dan jam yang sama; bukan rotasi.');
  const out = {...draft};
  for (const row of [...source,...target]) {
    const next = withTeam({...row, mapel:seed.mapel, mulai:timeForInput(seed.mulai), selesai:timeForInput(seed.selesai), ruangan:seed.ruangan || '', kelasgabung:'Ya'},teacherNames(seed));
    out[dateSlotKey(date,row.kelas,row.jam_ke)]={date,kelas:row.kelas,period:row.jam_ke,row:next,reason:reasonFor(row)};
  }
  return out;
}
