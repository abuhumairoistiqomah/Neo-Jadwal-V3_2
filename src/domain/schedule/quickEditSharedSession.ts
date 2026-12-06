import type { ScheduleItem } from '../models';
import { normalizeImportKey, normalizeImportClassKey, type ScheduleImportTeacherMaster } from '../scheduleImport';
import { parseScheduleClassMode } from './classMode';

export interface SharedMasterTarget {
  dayName: string; period: number; classNames: string[]; subject: string; roomId: string;
  startTime: string; endTime: string; teacherIds: string[]; combined: boolean;
}

// SQL uses trimmed, case-insensitive subjects and canonical room IDs, not fuzzy matching.
const subjectKey = (value: unknown) => String(value ?? '').trim().toLowerCase();
const roomKey = (value: unknown) => String(value ?? '').trim();
function clockKey(value: unknown): string {
  const s = String(value ?? '').trim();
  const m = /^(\d{1,2}):(\d{2})(?::(\d{2})(\.\d+)?)?$/.exec(s);
  if (!m) return s;
  return `${m[1].padStart(2,'0')}:${m[2]}:${m[3] || '00'}${(m[4] || '').replace(/0+$/, '').replace(/^\.$/, '')}`;
}

/** Conservative shared-room exemption: explicit combined mode, exact slot, subject,
 * canonical venue, clock and identical resolved teacher team. Unresolved aliases
 * never establish equality. This does not exempt class-slot collisions. */
export function matchingSharedMasterIds(rows: ScheduleItem[], teachers: ScheduleImportTeacherMaster[], target: SharedMasterTarget): Set<string> {
  const result = new Set<string>();
  const inputIds = [...new Set(target.teacherIds)].sort();
  if (!target.combined || !roomKey(target.roomId) || !subjectKey(target.subject) || !inputIds.length || inputIds.some(id => !id) || inputIds.length !== target.teacherIds.length) return result;
  const aliases = new Map<string, Set<string>>();
  for (const teacher of teachers) {
    for (const name of [teacher.full_name, teacher.short_name, teacher.legacy_name]) {
      const key = normalizeImportKey(name);
      if (!key) continue;
      const ids = aliases.get(key) || new Set<string>();
      ids.add(teacher.id); aliases.set(key, ids);
    }
  }
  const classes = new Set(target.classNames.map(normalizeImportClassKey));
  for (const row of rows) {
    if (parseScheduleClassMode(row.kelasgabung) !== 'COMBINED' || classes.has(normalizeImportClassKey(row.kelas))) continue;
    if (normalizeImportKey(row.hari) !== normalizeImportKey(target.dayName) || Number(row.jam_ke) !== target.period) continue;
    if (subjectKey(row.mapel) !== subjectKey(target.subject) || roomKey(row.ruangan) !== roomKey(target.roomId)) continue;
    if (clockKey(row.mulai) !== clockKey(target.startTime) || clockKey(row.selesai) !== clockKey(target.endTime)) continue;
    const names = [row.guru1,row.guru2,row.guru3,row.guru4,row.guru5,row.guru6].map(normalizeImportKey).filter(Boolean);
    const team: string[] = [];
    let resolved = true;
    for (const name of names) {
      const ids = aliases.get(name);
      if (!ids || ids.size !== 1) { resolved = false; break; }
      team.push([...ids][0]);
    }
    const unique = [...new Set(team)].sort();
    if (resolved && unique.length === inputIds.length && unique.every((id,i) => id === inputIds[i])) result.add(row.id);
  }
  return result;
}
