import type { LeaveRequestPeriodDraft, LeaveTeachingAssignmentDraft } from './leaveRequest';

export interface ServerLeaveAssignment {
  period: number;
  class_code: string;
  subject: string;
  source: LeaveTeachingAssignmentDraft['source'];
}

/** Fail closed on an incomplete/malformed response: empty assignments is valid only in a valid envelope. */
export function parseLeaveAssignmentDay(value: unknown, date: string): ServerLeaveAssignment[] {
  if (!value || typeof value !== 'object') throw new Error('Respons verifikasi JP tidak valid.');
  const row = value as { schedule_date?: unknown; assignments?: unknown };
  if (row.schedule_date !== date || !Array.isArray(row.assignments)) throw new Error('Respons verifikasi JP tidak sesuai tanggal.');
  const seen = new Set<string>();
  return row.assignments.map((item: unknown) => {
    if (!item || typeof item !== 'object') throw new Error('Penugasan JP tidak valid.');
    const a = item as ServerLeaveAssignment;
    if (!Number.isInteger(a.period) || a.period < 0 || a.period > 6 || typeof a.class_code !== 'string' || !a.class_code.trim() || typeof a.subject !== 'string' || !['MASTER','INCIDENTAL_OVERRIDE','INCIDENTAL_ADDITIONAL'].includes(a.source)) throw new Error('Penugasan JP tidak valid.');
    const key = `${a.period}|${a.class_code.trim().toLowerCase()}`;
    if (seen.has(key)) throw new Error('Penugasan JP server memiliki kelas duplikat.');
    seen.add(key);
    return a;
  });
}

/** Keep the original period universe (including already-recorded leave exclusions).
 * When assignments agree, preserve existing time, grouping and metadata. When they
 * differ, use only actual class assignments returned by the submit validator. */
export function reconcileLeaveAssignments(local: LeaveRequestPeriodDraft[], server: ServerLeaveAssignment[]): { slots: LeaveRequestPeriodDraft[]; correctedPeriods: number[] } {
  const correctedPeriods: number[] = [];
  const identity = (names: string[]) => [...new Set(names.map(n => n.trim().toLowerCase()))].sort().join('|');
  const slots = local.map((slot): LeaveRequestPeriodDraft => {
    const rows = server.filter(a => a.period === slot.period);
    const isTeaching = rows.length > 0;
    const sameClasses = identity(slot.assignments.map(a=>a.classCode)) === identity(rows.map(a=>a.class_code));
    // Keep virtual JP0's more informative duty label. For normal lessons, a
    // changed subject/source also invalidates old task text even if class matches.
    const sameDetails = slot.period === 0 || rows.every(row => slot.assignments.some(a =>
      a.classCode.trim().toLowerCase() === row.class_code.trim().toLowerCase()
      && (!row.subject.trim() || a.subject.trim() === row.subject.trim()) && a.source === row.source));
    if (slot.periodType === (isTeaching ? 'TEACHING' : 'FREE') && sameClasses && sameDetails) return slot;
    correctedPeriods.push(slot.period);
    if (!isTeaching) return {...slot, periodType:'FREE' as const, classCode:'JAM KOSONG', subject:slot.period===0?'Homeroom Session • tidak ada tugas wali kelas':'Tidak ada jadwal mengajar', source:'FREE' as const, assignments:[], isCombinedSession:false};
    const assignments = rows.map(a => ({classCode:a.class_code,subject:a.subject,source:a.source}));
    const source = rows.some(a=>a.source==='INCIDENTAL_ADDITIONAL')?'INCIDENTAL_ADDITIONAL':rows.some(a=>a.source==='INCIDENTAL_OVERRIDE')?'INCIDENTAL_OVERRIDE':'MASTER';
    return {...slot, periodType:'TEACHING' as const, classCode:rows.map(a=>a.class_code).join(' + '), subject:[...new Set(rows.map(a=>a.subject).filter(Boolean))].join(' + '), source, assignments, isCombinedSession:sameClasses && slot.isCombinedSession};
  });
  return {slots, correctedPeriods};
}
