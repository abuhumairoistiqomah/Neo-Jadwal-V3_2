import type { ScheduleItem } from '../models';
import { teachingSessionSignature } from './teachingSession';
import { normalizeImportKey } from '../scheduleImport';
export const teacherNames = (r: ScheduleItem) => [r.guru1,r.guru2,r.guru3,r.guru4,r.guru5,r.guru6].filter(Boolean);
export const slotKey = (r: ScheduleItem) => `${normalizeImportKey(r.kelas)}|${Number(r.jam_ke)}`;
export function sessionRows(seed: ScheduleItem, rows: ScheduleItem[]): ScheduleItem[] {
  const key = teachingSessionSignature(seed);
  return rows.filter(r => teachingSessionSignature(r) === key);
}
const minutes = (s:string) => { const [h,m] = String(s||'').split(':').map(Number); return h*60+m; };
export function overlaps(a:ScheduleItem,b:ScheduleItem):boolean {
  const [as,ae,bs,be] = [a.mulai,a.selesai,b.mulai,b.selesai].map(minutes);
  return [as,ae,bs,be].every(Number.isFinite) && ae>as && be>bs ? as<be&&bs<ae : Number(a.jam_ke)===Number(b.jam_ke);
}
export function findSwapTargets(source:ScheduleItem[], rows:ScheduleItem[], incoming:string):ScheduleItem[][] {
  const exclude = new Set(source.map(slotKey));
  const groups = new Map<string,ScheduleItem[]>();
  for(const row of rows) {
    if(exclude.has(slotKey(row)) || !source.some(s=>overlaps(s,row)) || !teacherNames(row).some(n=>normalizeImportKey(n)===normalizeImportKey(incoming))) continue;
    groups.set(teachingSessionSignature(row),sessionRows(row,rows));
  }
  return [...groups.values()];
}
export function replaceTeacher(team:string[], outgoing:string, incoming:string):string[] {
  if(!team.includes(outgoing)||team.includes(incoming)) throw Error('Tim guru berubah atau guru sudah menjadi anggota tim.');
  return team.map(t=>t===outgoing?incoming:t);
}
