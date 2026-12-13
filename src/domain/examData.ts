/** Normalized draft contract for EX02A. Excel parsing/alias matching is deliberately separate. */
export interface ExamSessionKey { exam_date: string; session_code: string }
export interface ExamSlotKey extends ExamSessionKey { room_code: string }
export interface ExamSession extends ExamSessionKey { start_time: string; end_time: string }
export interface ExamRoom { room_code: string; physical_room_id: string | null }
export interface ExamRoomClass { room_code: string; class_id: string }
export interface ExamSlot extends ExamSlotKey { teacher_id: string | null; supervisor_no?: 1|2 }
export interface ExamSubject extends ExamSlotKey { class_id: string; subject: string }
export interface ExamDraftControl extends ExamSessionKey { teacher_id: string; area: string }
export interface ExamDraftData { split_session_schema?: 1; supervisor_schema?: 2; controlling?: ExamDraftControl[]; sessions: ExamSession[]; rooms: ExamRoom[]; room_classes: ExamRoomClass[]; slots: ExamSlot[]; subjects: ExamSubject[] }
export interface ExamDataSummary { supervisor_schema?: 2; import_dates?: string[]; controlling?: number; event_id: string; status: 'DRAFT'|'PUBLISHED'|'FINALIZED'; updated_at: string; sessions: number; rooms: number; exam_slots: number; assigned: number; waiting: number; subjects: number }
export function countExamDraft(data: ExamDraftData) {
  const slots=data.slots.filter(s=>s.session_code!=='HR');
  const assigned=slots.filter(s=>s.teacher_id!==null).length;
  return {sessions:data.sessions.length,rooms:data.rooms.length,exam_slots:slots.length,assigned,waiting:slots.length-assigned,subjects:data.subjects.length};
}
/** Reject malformed summaries rather than display unavailable data as zero. */
export function isExamDataSummary(value: unknown,eventId: string): value is ExamDataSummary {
  if(!value||typeof value!=='object')return false;
  const s=value as ExamDataSummary;
  return s.event_id===eventId && ['DRAFT','PUBLISHED','FINALIZED'].includes(s.status) && typeof s.updated_at==='string' && Number.isFinite(Date.parse(s.updated_at)) &&
    [s.sessions,s.rooms,s.exam_slots,s.assigned,s.waiting,s.subjects].every(n=>Number.isSafeInteger(n)&&n>=0) && s.assigned+s.waiting===s.exam_slots && (s.import_dates===undefined || (Array.isArray(s.import_dates)&&s.import_dates.every(d=>typeof d==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(d)))) && (s.controlling===undefined || (Number.isSafeInteger(s.controlling)&&s.controlling>=0));
}

/** Only non-empty duty dates are eligible for published replacement. */
export function examImportTargetDates(data:ExamDraftData):string[]{return [...new Set([...data.slots,...(data.controlling||[])].map(x=>x.exam_date))].sort();}
