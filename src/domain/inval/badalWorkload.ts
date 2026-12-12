import type { EffectiveScheduleItem } from '../schedule/effectiveSchedule';
import { getSchoolWeekDateStrings } from '../date';

/** Badal workload only: JP-0 remains an operational duty, never a teaching JP.
 * Do not reuse this predicate for Management Analytics or leave eligibility. */
export function isBadalTeachingSlot(period: number, subject = ''): boolean {
  return Number.isInteger(period) && period >= 1 && period <= 6
    && !/\bhome[\s-]*room\b|\bjp[\s-]*0\b/i.test(subject);
}

export interface BadalWorkload {
  jpAsli: number;
  jpKalender: number;
  jpIzin: number;
  /** Only substitute slots that add to the remaining regular workload. */
  jpBadal: number;
  jpEfektif: number;
  effectiveSlots: Set<string>;
  substituteSlots: Set<string>;
}

export function emptyBadalWorkload(): BadalWorkload {
  return { jpAsli: 0, jpKalender: 0, jpIzin: 0, jpBadal: 0, jpEfektif: 0,
    effectiveSlots: new Set<string>(), substituteSlots: new Set<string>() };
}

const nameKey = (name: string) => name.trim().toLowerCase();
type SlotSets = { base: Set<string>; active: Set<string>; regular: Set<string>; badal: Set<string> };
const newSets = (): SlotSets => ({ base: new Set(), active: new Set(), regular: new Set(), badal: new Set() });

function summarize(sets: SlotSets, date?: string): BadalWorkload {
  const filter = (items: Set<string>) => new Set([...items].filter(key => !date || key.startsWith(`${date}|`)));
  const base = filter(sets.base);
  const active = filter(sets.active);
  const regular = filter(sets.regular);
  const substituteSlots = filter(sets.badal);
  const effectiveSlots = new Set([...regular, ...substituteSlots]);
  return {
    jpAsli: base.size,
    jpKalender: base.size - active.size,
    jpIzin: active.size - regular.size,
    jpBadal: [...substituteSlots].filter(key => !regular.has(key)).length,
    jpEfektif: effectiveSlots.size,
    effectiveSlots,
    substituteSlots,
  };
}

/** Uses the canonical dated schedule after incidental, leave and calendar resolution.
 * A combined class or overlapping assignment occupies one date+JP per teacher.
 * Cancelled rows and unmatched historical logs do not create teaching workload. */
export function buildBadalWorkloads(rows: readonly EffectiveScheduleItem[], selectedDate: string) {
  const byTeacher = new Map<string, SlotSets>();
  const get = (teacher: string) => {
    const key = nameKey(teacher);
    let sets = byTeacher.get(key);
    if (!sets) { sets = newSets(); byTeacher.set(key, sets); }
    return sets;
  };
  for (const row of rows) {
    const period = Number(row.jam_ke);
    if (!isBadalTeachingSlot(period, row.mapel)) continue;
    const slotKey = `${row.tanggal}|${period}`;
    const absent = new Set(row.absentTeachers.map(nameKey));
    for (const teacher of row.scheduledTeachers) {
      if (!nameKey(teacher)) continue;
      const sets = get(teacher);
      sets.base.add(slotKey);
      if (row.isActive) {
        sets.active.add(slotKey);
        if (!absent.has(nameKey(teacher))) sets.regular.add(slotKey);
      }
    }
    if (row.isActive) {
      for (const teacher of row.substituteTeachers) {
        if (nameKey(teacher)) get(teacher).badal.add(slotKey);
      }
    }
  }
  const daily = new Map<string, BadalWorkload>();
  const weekly = new Map<string, BadalWorkload>();
  for (const [teacher, sets] of byTeacher) {
    daily.set(teacher, summarize(sets, selectedDate));
    weekly.set(teacher, summarize(sets));
  }
  return { teacherDailyLoads: daily, teacherWeeklyLoads: weekly };
}

/** Project by union, not addition: a selected or saved JP cannot add twice. */
export function projectBadalSlots(load: BadalWorkload, date: string,
  periods: Iterable<number>): Set<string> {
  const result = new Set(load.effectiveSlots);
  for (const period of periods) {
    if (isBadalTeachingSlot(period)) result.add(`${date}|${period}`);
  }
  return result;
}

/** Both editors use the identical school-week boundary. Resolve each date once. */
export function resolveBadalWeekRows(selectedDate: string, resolveDay: (date: string) => readonly EffectiveScheduleItem[]): EffectiveScheduleItem[] {
  return getSchoolWeekDateStrings(selectedDate).flatMap(({dateStr}) => [...resolveDay(dateStr)]);
}

/** Human-readable evidence for the existing slot-based accounting; never count class rows. */
export function formatBadalLoadBreakdown(load: BadalWorkload): string {
  return `${load.jpAsli} asli, −${load.jpKalender} kal, −${load.jpIzin} izin, +${load.jpBadal} Badal = ${load.jpEfektif} JP`;
}

export function badalDailyPeriods(load: BadalWorkload, date: string): number[] {
  return [...load.effectiveSlots].filter(key => key.startsWith(`${date}|`))
    .map(key => Number(key.split('|')[1])).sort((a,b) => a-b);
}
