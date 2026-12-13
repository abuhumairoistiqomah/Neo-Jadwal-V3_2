import {examTimeOverlap} from './examSessionGroups';
import {expandExamTimingSessions,examTimingCode,validExamGroupTimes,type ExamGroupTimes} from './examSchedule';
export interface ExamControlAssignment {timing_code?:string;id:string;teacher_id:string;name:string;session:string;area:string;deleted:boolean}
export interface ExamControlDay {event_id:string;date:string;updated_at:string;sessions:{code:string;start:string;end:string;group_times?:ExamGroupTimes|null}[];teachers:{id:string;name:string}[];assignments:ExamControlAssignment[]}
export function isExamControlDay(v:unknown,event:string,date:string):v is ExamControlDay{if(!v||typeof v!=='object')return false;const d=v as ExamControlDay;return d.event_id===event&&d.date===date&&typeof d.updated_at==='string'&&Number.isFinite(Date.parse(d.updated_at))&&Array.isArray(d.sessions)&&d.sessions.every(s=>s&&typeof s.code==='string'&&typeof s.start==='string'&&typeof s.end==='string'&&s.start<s.end&&validExamGroupTimes(s.group_times))&&Array.isArray(d.teachers)&&d.teachers.every(t=>t&&typeof t.id==='string'&&typeof t.name==='string')&&Array.isArray(d.assignments)&&d.assignments.every(a=>a&&typeof a.id==='string'&&typeof a.teacher_id==='string'&&typeof a.name==='string'&&typeof a.session==='string'&&typeof a.area==='string'&&typeof a.deleted==='boolean');}

import type {ExamBadalDay,ExamBadalTeacher} from './examBadal';
export interface ExamControlAvailability extends ExamControlDay { availability:ExamBadalDay }
/** Never combine two different revisions or incomplete teacher/session data. */
export function combineExamControlDay(control:ExamControlDay,availability:ExamBadalDay):ExamControlAvailability{
 if(control.updated_at!==availability.updated_at||control.sessions.length!==availability.sessions.length||control.sessions.some(s=>!availability.sessions.some(a=>a.session_code===s.code&&a.start_time===s.start&&a.end_time===s.end&&JSON.stringify(a.group_times||null)===JSON.stringify(s.group_times||null)))||control.teachers.length!==availability.teachers.length||control.teachers.some(t=>!availability.teachers.some(a=>a.id===t.id)))throw new Error('Exam changed; reload first');
 return {...control,availability};
}
export interface ExamControlChoice {teacher:ExamBadalTeacher;disabled:boolean;reason:string;controlDaily:number}
/** Committee urgency governs Badal, not explicitly assigned controlling duties. */
export function examControlTimingCode(day:ExamControlAvailability,session:string,editId:string|null,area=''):string {
 const s=day.sessions.find(s=>s.code===session);if(!s?.group_times)return session;
 const i=/\bIKHWAN\b/i.test(area),a=/\bAKHWAT\b/i.test(area);
 if(i!==a)return session+(i?'I':'A');
 const old=day.assignments.find(x=>x.id===editId&&x.session===session&&x.area===area);
 return old?.timing_code||'';
}
export function examControlChoices(day:ExamControlAvailability,session:string,editId:string|null,area=''):ExamControlChoice[]{
 if(!day.sessions.some(s=>s.code===session))return [];
 const target=examControlTimingCode(day,session,editId,area);if(!target)return [];
 const windows=expandExamTimingSessions(day.availability.sessions);
 const choices=day.availability.teachers.map(teacher=>{
  const duties=day.assignments.filter(a=>!a.deleted&&a.teacher_id===teacher.id);
  const overlaps=(base:string,code:string)=>{if(base===session)return true;const a=windows.find(s=>s.session_code===code),b=windows.find(s=>s.session_code===target);return Boolean(a&&b&&examTimeOverlap(a,b));};
  const otherDuty=duties.some(a=>overlaps(a.session,a.timing_code||a.session)&&a.id!==editId);
  const ownDuty=duties.some(a=>overlaps(a.session,a.timing_code||a.session)&&a.id===editId);
  const supervises=day.availability.slots.some(s=>overlaps(s.session_code,examTimingCode(s))&&s.effective_id===teacher.id);
  const state=teacher.states[target];
  const reason=state==='LEAVE'?'Izin':supervises?'Sedang mengawas':otherDuty?'Tugas controlling':state==='FREE'||(state==='BUSY'&&ownDuty)?'':'Tidak tersedia';
  return {teacher,disabled:Boolean(reason),reason,controlDaily:duties.length};
 });
 return choices.sort((a,b)=>Number(a.disabled)-Number(b.disabled)||a.teacher.total-b.teacher.total||a.teacher.minutes-b.teacher.minutes||a.teacher.daily-b.teacher.daily||a.controlDaily-b.controlDaily||a.teacher.full_name.localeCompare(b.teacher.full_name)||a.teacher.id.localeCompare(b.teacher.id));
}
