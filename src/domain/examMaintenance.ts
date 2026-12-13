import type {ExamCalendarSession,ExamIdentity} from './examSchedule';
export interface EditableExamSlot {supervisor_no?:1|2;session_code:string;room_code:string;teacher_id:string|null;subjects:{class_id:string;subject:string}[]}
export interface ExamEditDay {timing_overlay_schema?:1;supervisor_schema?:2;updated_at:string;sessions:ExamCalendarSession[];rooms:string[];teachers:ExamIdentity[];room_classes:{room_code:string;id:string;name:string;group?:'I'|'A'|null}[];controls?:{id:string;session_code:string;area:string;teacher_name:string;group:'I'|'A'|null}[];protected_sessions?:string[];slots:EditableExamSlot[]}
export type ExamMaintenanceAction='EVENT_DELETE'|'LEAVE_EDIT'|'LEAVE_DELETE'|'LEAVE_DECIDE'|'SESSION_SAVE'|'SESSION_DELETE'|'SLOT_SAVE'|'SLOT_DELETE';
export function examLeaveCardClass(status:string):string{return status==='APPROVED'?'bg-emerald-50 border-emerald-200':status==='REJECTED'?'bg-rose-50 border-rose-200':'bg-white border-slate-200';}
export function validSessionTime(start:string,end:string):boolean{return /^([01]\d|2[0-3]):[0-5]\d$/.test(start)&&/^([01]\d|2[0-3]):[0-5]\d$/.test(end)&&start<end;}
export function isExamEditDay(v:unknown):v is ExamEditDay {if(!v||typeof v!=='object')return false;const d=v as ExamEditDay;return typeof d.updated_at==='string'&&Number.isFinite(Date.parse(d.updated_at))&&Array.isArray(d.sessions)&&d.sessions.every(s=>s&&typeof s.exam_date==='string'&&typeof s.session_code==='string'&&typeof s.start_time==='string'&&typeof s.end_time==='string')&&Array.isArray(d.rooms)&&d.rooms.every(r=>typeof r==='string')&&Array.isArray(d.teachers)&&d.teachers.every(t=>t&&typeof t.id==='string'&&typeof t.name==='string')&&Array.isArray(d.room_classes)&&d.room_classes.every(c=>c&&typeof c.id==='string'&&typeof c.room_code==='string'&&typeof c.name==='string')&&Array.isArray(d.slots)&&d.slots.every(s=>s&&(s.supervisor_no===undefined||s.supervisor_no===1||s.supervisor_no===2)&&typeof s.session_code==='string'&&typeof s.room_code==='string'&&(s.teacher_id===null||typeof s.teacher_id==='string')&&Array.isArray(s.subjects)&&s.subjects.every(p=>p&&typeof p.class_id==='string'&&typeof p.subject==='string'));}

/** Compare actual clock values, including seconds persisted by older imports. */
export function hasSessionTimeChange(session:Pick<ExamCalendarSession,'start_time'|'end_time'>|undefined,start:string,end:string):boolean {
 if(!session||!validSessionTime(start,end))return false;
 const same=(old:string,value:string)=>old.slice(0,5)===value&&Number(old.slice(6)||0)===0;
 return !same(session.start_time,start)||!same(session.end_time,end);
}
