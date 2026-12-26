import type { LogIzinItem, Teacher } from '../models';
import { normalizeDateString } from '../date';
import { deriveMissingTaskActions } from '../actionCenter';

/** Snapshot indicators, not HRIS attendance or an authoritative leave-request count.
 * Coverage is counted as persisted rows (class/JP), not sessions or persons. */
export function managementWorkspaceSummary(teachers: Teacher[], logs: LogIzinItem[], today: string) {
  const active = logs.filter(log => !['CANCELLED', 'EXPIRED'].includes(String(log.coverage_status || '').toUpperCase()));
  const todayRows = active.filter(log => normalizeDateString(log.tanggal) === today);
  const assigned = todayRows.filter(log => ['ASSIGNED', 'COMPLETED'].includes(String(log.coverage_status || '').toUpperCase()) && Boolean(log.guru_pengganti?.trim()));
  const waiting = todayRows.filter(log => String(log.coverage_status || '').toUpperCase() === 'WAITING');
  const missing = deriveMissingTaskActions(active, today);
  return {
    directoryCount: teachers.filter(teacher => Boolean(teacher.nama?.trim())).length,
    coverageCount: todayRows.length,
    assignedCount: assigned.length,
    waitingCount: waiting.length,
    otherCount: todayRows.length - assigned.length - waiting.length,
    missingTasks: missing,
    missingToday: missing.filter(task => task.scheduleDate === today).length,
    waitingRows: [...waiting].sort((a,b) => Number(a.jam_ke)-Number(b.jam_ke) || a.kelas.localeCompare(b.kelas,'id-ID')),
  };
}

export interface WorkspaceLesson {
  id: string;
  jam_ke: number;
  mapel: string;
  kelas: string;
  isInval: boolean;
  isCancelledForInval: boolean;
  isCancelledForKalender: boolean;
  teacherUnavailable: { unavailable: boolean };
  dutyConflict: boolean;
  isConflict: boolean;
  kelasgabung: string;
  /** A verified single clock shared by all rows in this card; undefined when ambiguous. */
  clock?: string;
}
function attention(row: WorkspaceLesson) {
  return row.dutyConflict || (row.isConflict && !['iya','ya','bergantian'].includes(row.kelasgabung.toLowerCase()));
}
export function summarizeTeacherWorkspace(rows: readonly WorkspaceLesson[]) {
  const valid = rows.filter(row => Number.isInteger(row.jam_ke) && row.jam_ke >= 0 && row.jam_ke <= 6);
  const active = valid.filter(row => !row.isCancelledForInval && !row.isCancelledForKalender && !row.teacherUnavailable.unavailable);
  const count = (items: readonly WorkspaceLesson[]) => new Set(items.map(row => row.jam_ke)).size;
  return {
    regular: count(active.filter(row => !row.isInval)),
    badal: count(active.filter(row => row.isInval)),
    attention: count(valid.filter(row => row.isCancelledForInval || row.isCancelledForKalender || row.teacherUnavailable.unavailable || attention(row))),
    active: [...active].sort((a,b) => a.jam_ke-b.jam_ke),
  };
}
function clockMinutes(value: string): number | null {
  const match = /^(\d{1,2}):(\d{2})(?::\d{2})?$/.exec(value.trim());
  if (!match || Number(match[1]) > 23 || Number(match[2]) > 59) return null;
  return Number(match[1])*60 + Number(match[2]);
}
function interval(clock?: string) {
  const parts = (clock || '').split(/\s*[-–]\s*/);
  if (parts.length !== 2) return null;
  const start = clockMinutes(parts[0]), end = clockMinutes(parts[1]);
  return start === null || end === null || end <= start ? null : { start, end };
}
export function schoolClockMinutes(now = new Date()) {
  const parts = new Intl.DateTimeFormat('en-GB',{timeZone:'Asia/Jakarta',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).formatToParts(now);
  return Number(parts.find(part=>part.type==='hour')?.value)*60 + Number(parts.find(part=>part.type==='minute')?.value);
}
/** Is this lesson time ("08:40 - 09:40") running at this minute? End time is no longer running. */
export function isClockNow(clock: string | undefined, minutes: number) {
  const time = interval(clock);
  return time !== null && time.start <= minutes && minutes < time.end;
}
/** A schedule projection, never physical teaching/attendance. If any clock or
 * conflict is uncertain, show the first planned JP instead of claiming "next". */
export function pickWorkspaceLesson(active: readonly WorkspaceLesson[], date: string, today: string, minutes: number) {
  if (!active.length) return { kind: 'empty' as const, rows: [] as WorkspaceLesson[] };
  const first = () => ({ kind: 'first' as const, rows: active.filter(row=>row.jam_ke===Math.min(...active.map(item=>item.jam_ke))) });
  if (date !== today || !Number.isFinite(minutes) || active.some(row=>!interval(row.clock) || attention(row))) return first();
  const timed = active.map(row=>({row, time:interval(row.clock)!}));
  const current = timed.filter(item=>item.time.start<=minutes && minutes<item.time.end);
  if (current.length) return { kind:'current' as const, rows:current.map(item=>item.row) };
  const future = timed.filter(item=>item.time.start>minutes).sort((a,b)=>a.time.start-b.time.start);
  if (!future.length) return { kind:'done' as const, rows:[] as WorkspaceLesson[] };
  return {kind:'next' as const,rows:future.filter(item=>item.time.start===future[0].time.start).map(item=>item.row)};
}
