import {validExamDate, type ExamEvent} from './examFoundation';
export type ExamPage = 'exam-dashboard'|'exam-personal'|'exam-class'|'exam-room';
export const examPages: readonly ExamPage[]=['exam-dashboard','exam-personal','exam-class','exam-room'];
export function isExamPage(page: string): page is ExamPage {return examPages.includes(page as ExamPage);}
export interface PublicExamEvent extends ExamEvent {active:boolean}
export interface ExamIdentity {id:string;name:string}
export interface ExamCalendarSession {exam_date:string;session_code:string;start_time:string;end_time:string}
export interface ExamDirectory {teachers:ExamIdentity[];classes:ExamIdentity[];rooms:string[];dates:string[];sessions?:ExamCalendarSession[]}
export function defaultExamDate(dates:string[],today:string):string{return dates.includes(today)?today:dates.find(d=>d>=today)||dates[dates.length-1]||today;}
export function schoolClock(now=new Date()):string{return new Intl.DateTimeFormat('en-GB',{timeZone:'Asia/Jakarta',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).format(now);}
export function currentExamSession(sessions:ExamCalendarSession[],date:string,today:string,clock:string):string|null{return date===today?(sessions.find(s=>s.exam_date===date&&s.start_time.slice(0,5)<=clock&&clock<s.end_time.slice(0,5))?.session_code||null):null;}
export function personalExamTimeline(sessions:ExamCalendarSession[],rows:ExamReadSlot[],dates:string[]){return dates.flatMap(date=>{const day=sessions.filter(s=>s.exam_date===date);const codes=new Set(['S1','S2','S3',...day.map(s=>s.session_code),...rows.filter(r=>r.exam_date===date).map(r=>r.session_code)]);return [...codes].sort((a,b)=>a==='HR'?-1:b==='HR'?1:Number(a.slice(1))-Number(b.slice(1))).map(code=>({date,code,session:day.find(s=>s.session_code===code),slots:rows.filter(r=>r.exam_date===date&&r.session_code===code)}));});}
export interface ExamReadSlot {supervisor_no?:1|2;duty_kind?:'CONTROLLING';control_id?:string;exam_date:string;session_code:string;start_time:string;end_time:string;room_code:string;teacher_id:string|null;teacher_name:string|null;leave_approved?:boolean;original_teacher_id?:string|null;original_teacher_name?:string|null;is_badal?:boolean;original_whatsapp?:string|null;original_gender?:string|null;substitute_gender?:string|null;substitute_whatsapp?:string|null;subjects:{class_id:string;class_name:string;subject:string}[]}
export interface ExamReadFilter {date:string|null;teacher:string|null;classId:string|null;room:string|null}
export function hasExamFilter(f:ExamReadFilter):boolean{return Boolean(f.date||f.teacher||f.classId||f.room);}
export function activeExam(events:PublicExamEvent[],today:string):PublicExamEvent|undefined{return events.find(e=>e.status==='PUBLISHED'&&e.date_start<=today&&today<=e.date_end);}
export function defaultExamEvent(events:PublicExamEvent[],today:string):string{return activeExam(events,today)?.id||events[0]?.id||'';}
export function initialExamMode(page:string,manual:string|null,events:PublicExamEvent[],today:string):boolean {return isExamPage(page)|| (page==='dashboard'&&(manual==='exam'||(manual!=='regular'&&Boolean(activeExam(events,today)))));}
export function examDayCounts(rows:ExamReadSlot[]){const exams=rows.filter(r=>r.session_code!=='HR'&&r.duty_kind!=='CONTROLLING');return {slots:exams.length,assigned:exams.filter(r=>r.teacher_id!==null&&!r.leave_approved).length,waiting:exams.filter(r=>r.teacher_id===null||r.leave_approved).length,rooms:new Set(exams.map(r=>r.room_code)).size};}
export function isPublicExamEvents(value:unknown):value is PublicExamEvent[]{return Array.isArray(value)&&value.every((e:PublicExamEvent)=>e&&typeof e.id==='string'&&typeof e.title==='string'&&['PUBLISHED','FINALIZED'].includes(e.status)&&typeof e.date_start==='string'&&typeof e.date_end==='string'&&validExamDate(e.date_start)&&validExamDate(e.date_end)&&e.date_start<=e.date_end&&typeof e.active==='boolean'&&typeof e.updated_at==='string'&&Number.isFinite(Date.parse(e.updated_at)));}
const isIdentity=(v:unknown):v is ExamIdentity=>Boolean(v&&typeof v==='object'&&typeof (v as ExamIdentity).id==='string'&&typeof (v as ExamIdentity).name==='string');
export function isExamDirectory(v:unknown):v is ExamDirectory{if(!v||typeof v!=='object')return false;const d=v as ExamDirectory;return Array.isArray(d.teachers)&&d.teachers.every(isIdentity)&&Array.isArray(d.classes)&&d.classes.every(isIdentity)&&Array.isArray(d.rooms)&&d.rooms.every(r=>typeof r==='string')&&Array.isArray(d.dates)&&d.dates.every(r=>typeof r==='string'&&validExamDate(r))&&(d.sessions===undefined||(Array.isArray(d.sessions)&&d.sessions.every(s=>s&&validExamDate(s.exam_date)&&/^(HR|S[1-9][0-9]?)$/.test(s.session_code)&&typeof s.start_time==='string'&&typeof s.end_time==='string'&&s.start_time<s.end_time)));}
export function isExamReadSlots(v:unknown):v is ExamReadSlot[]{return Array.isArray(v)&&v.every((r:ExamReadSlot)=>r&&(r.supervisor_no===undefined||r.supervisor_no===1||r.supervisor_no===2)&&(r.duty_kind===undefined||r.duty_kind==='CONTROLLING'&&typeof r.control_id==='string'&&r.subjects?.length===0&&typeof r.teacher_id==='string')&&typeof r.exam_date==='string'&&validExamDate(r.exam_date)&&typeof r.session_code==='string'&&typeof r.start_time==='string'&&typeof r.end_time==='string'&&typeof r.room_code==='string'&&(r.teacher_id===null||typeof r.teacher_id==='string')&&(r.teacher_name===null||typeof r.teacher_name==='string')&&(r.leave_approved===undefined||typeof r.leave_approved==='boolean')&&(r.is_badal===undefined||typeof r.is_badal==='boolean')&&(r.original_teacher_id===undefined||r.original_teacher_id===null||typeof r.original_teacher_id==='string')&&(r.original_teacher_name===undefined||r.original_teacher_name===null||typeof r.original_teacher_name==='string')&&(r.original_whatsapp==null||typeof r.original_whatsapp==='string')&&(r.substitute_whatsapp==null||typeof r.substitute_whatsapp==='string')&&Array.isArray(r.subjects)&&r.subjects.every(s=>s&&typeof s.class_id==='string'&&typeof s.class_name==='string'&&typeof s.subject==='string'));}
export const EXAM_CONTEXT_CHANGED='neo-exam-context-changed';

/** Match regular timetable colors; leave/replaced takes precedence over Badal. */
export function examSlotTone(rows:ExamReadSlot[],teacher:string,configured=true):string {
 if(!rows.length)return configured?'bg-rose-50 border-rose-200':'bg-rose-50/50 border-rose-100';
 const own=rows.filter(r=>r.teacher_id===teacher&&!r.leave_approved);
 if(teacher&&own.length===0&&(rows.some(r=>r.leave_approved||r.is_badal&&r.original_teacher_id===teacher)))return 'bg-rose-50 border-rose-200 text-rose-900';
 if(own.some(r=>r.duty_kind==='CONTROLLING')||!teacher&&rows.some(r=>r.duty_kind==='CONTROLLING'&&!r.leave_approved))return 'bg-sky-50 border-sky-200 text-sky-900';
 if(own.some(r=>r.is_badal)||!teacher&&rows.some(r=>r.is_badal&&!r.leave_approved))return 'bg-amber-50 border-amber-200 text-amber-900';
 return 'bg-white border-slate-200';
}

/** Room/class views group independent supervisor positions without duplicating subjects. */
export function groupExamRoomRows(rows:ExamReadSlot[]):ExamReadSlot[][] {
 const groups=new Map<string,ExamReadSlot[]>();
 for(const r of rows){const key=r.duty_kind==='CONTROLLING'?`control:${r.control_id}`:JSON.stringify([r.exam_date,r.session_code,r.room_code]);const group=groups.get(key)||[];group.push(r);groups.set(key,group);}
 return [...groups.values()].map(g=>g.sort((a,b)=>(a.supervisor_no||1)-(b.supervisor_no||1)));
}
