import {isExamUrgency,type ExamUrgency} from './examCommittee';
import {expandExamTimingSessions,validExamGroupTimes,examTimingCode,type ExamGroupTimes} from './examSchedule';
export type ExamAvailabilityState='FREE'|'BUSY'|'LEAVE';
export interface ExamBadalTeacher {id:string;full_name:string;gender:string;total:number;daily:number;badal:number;minutes:number;states:Record<string,ExamAvailabilityState>;review_flags?:Record<string,string[]>;committee_urgency?:ExamUrgency|null;controlling_sessions?:string[]}
export interface ExamBadalSlot {timing_code?:string;start_time?:string;end_time?:string;supervisor_no?:1|2;session_code:string;room_code:string;original_id:string|null;original_name:string|null;effective_id:string|null;effective_name:string|null;is_badal:boolean;waiting:boolean;note:string|null}
export interface ExamBadalDay {updated_at:string;sessions:{session_code:string;start_time:string;end_time:string;group_times?:ExamGroupTimes|null}[];teachers:ExamBadalTeacher[];slots:ExamBadalSlot[]}
export function isExamBadalDay(v:unknown):v is ExamBadalDay {
 if(!v||typeof v!=='object')return false;const d=v as ExamBadalDay;
 const str=(x:unknown)=>typeof x==='string';const nullable=(x:unknown)=>x===null||str(x);const num=(x:unknown)=>typeof x==='number'&&Number.isFinite(x)&&x>=0;
 return str(d.updated_at)&&Number.isFinite(Date.parse(d.updated_at))&&Array.isArray(d.sessions)&&d.sessions.every(s=>s&&str(s.session_code)&&str(s.start_time)&&str(s.end_time)&&s.start_time<s.end_time&&validExamGroupTimes(s.group_times))&&Array.isArray(d.teachers)&&d.teachers.every(t=>t&&str(t.id)&&str(t.full_name)&&str(t.gender)&&num(t.total)&&num(t.daily)&&num(t.badal)&&num(t.minutes)&&(t.controlling_sessions===undefined||(Array.isArray(t.controlling_sessions)&&t.controlling_sessions.every(str)))&&(t.committee_urgency==null||isExamUrgency(t.committee_urgency))&&t.states&&typeof t.states==='object'&&expandExamTimingSessions(d.sessions).every(s=>['FREE','BUSY','LEAVE'].includes(t.states[s.session_code]))&&(t.review_flags===undefined||(t.review_flags!==null&&typeof t.review_flags==='object'&&expandExamTimingSessions(d.sessions).every(s=>Array.isArray(t.review_flags?.[s.session_code])&&t.review_flags?.[s.session_code].every(str)))))&&Array.isArray(d.slots)&&d.slots.every(s=>s&&(s.supervisor_no===undefined||s.supervisor_no===1||s.supervisor_no===2)&&str(s.session_code)&&str(s.room_code)&&nullable(s.original_id)&&nullable(s.original_name)&&nullable(s.effective_id)&&nullable(s.effective_name)&&typeof s.is_badal==='boolean'&&typeof s.waiting==='boolean'&&nullable(s.note));
}
export function examBadalCandidates(teachers:ExamBadalTeacher[],slot:ExamBadalSlot){return teachers.filter(t=>t.id!==slot.original_id&&t.committee_urgency!=='IMPORTANT'&&!t.controlling_sessions?.includes(examTimingCode(slot))&&t.states[examTimingCode(slot)]==='FREE').sort((a,b)=>Number(a.committee_urgency==='NORMAL')-Number(b.committee_urgency==='NORMAL')||a.total-b.total||a.minutes-b.minutes||a.daily-b.daily||a.badal-b.badal||a.full_name.localeCompare(b.full_name)||a.id.localeCompare(b.id));}

/** Keep all active teachers visible, but allow only free candidates or a healthy existing substitute. */
export function examBadalChoices(teachers:ExamBadalTeacher[],slot:ExamBadalSlot){
 const candidates=examBadalCandidates(teachers,slot);
 const current=slot.is_badal&&!slot.waiting?teachers.find(x=>x.id===slot.effective_id&&x.committee_urgency!=='IMPORTANT'&&!x.controlling_sessions?.includes(examTimingCode(slot))&&x.states[examTimingCode(slot)]==='BUSY'):undefined;
 const allowed=current&&!candidates.some(x=>x.id===current.id)?[current,...candidates]:candidates;
 const ids=new Set(allowed.map(x=>x.id));
 return [...allowed.map(teacher=>({teacher,disabled:false,reason:''})),...teachers.filter(x=>!ids.has(x.id)).sort((a,b)=>a.full_name.localeCompare(b.full_name)||a.id.localeCompare(b.id)).map(teacher=>({teacher,disabled:true,reason:teacher.committee_urgency==='IMPORTANT'?'Panitia ujian — Penting':teacher.controlling_sessions?.includes(examTimingCode(slot))?'Tugas controlling':teacher.states[examTimingCode(slot)]==='LEAVE'?'Izin':teacher.states[examTimingCode(slot)]==='BUSY'?'Sedang mengawas':teacher.id===slot.original_id?'Pengawas asal':'Tidak tersedia'}))];
}

/** Exam sessions supersede the regular master timetable. Preserve all other advisory flags. */
export function examDayWithoutMasterKbmWarning(day:ExamBadalDay):ExamBadalDay {
 return {...day,teachers:day.teachers.map(teacher=>teacher.review_flags===undefined?teacher:{...teacher,review_flags:Object.fromEntries(Object.entries(teacher.review_flags).map(([session,flags])=>[session,flags.filter(flag=>flag!=='Indikasi bentrok jadwal master KBM')]))})};
}
