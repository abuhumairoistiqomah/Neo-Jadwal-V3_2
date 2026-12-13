import type {ExamEditDay} from './examMaintenance';
import type {ExamBadalTeacher} from './examBadal';
import {examSessionGroup} from './examSessionGroups';
import {isAnalyticsPlaceholderTeacher} from './managementAnalytics';
export function nextExamSupervisorPosition(day:ExamEditDay,code:string,room:string):1|2|null {
 if(!room||!day.rooms.includes(room)||!day.sessions.some(s=>s.session_code===code)||code==='HR')return null;
 const slots=day.slots.filter(s=>s.session_code===code&&s.room_code===room);
 const first=slots.find(s=>(s.supervisor_no||1)===1), second=slots.find(s=>s.supervisor_no===2);
 // Never replace an existing slot (even WAITING). Existing vacancies belong to Badal.
 return second?null:first?2:1;
}
export function quickAddTimingCode(day:ExamEditDay,code:string,room:string,subjects:{class_id:string;subject:string}[]):string|null {
 const session=day.sessions.find(s=>s.session_code===code);if(!session||!subjects.length)return null;
 const groups=subjects.map(s=>day.room_classes.find(c=>c.room_code===room&&c.id===s.class_id)?.group);
 if(!session.group_times&&examSessionGroup(code)==='SHARED')return code;
 if(!groups[0]||!groups.every(g=>g===groups[0]))return null;
 if(session.group_times)return code+groups[0];
 return code.endsWith(groups[0])?code:null;
}
export function quickAddTeacherChoices(teachers:ExamBadalTeacher[],timingCode:string|null){
 return teachers.filter(t=>!isAnalyticsPlaceholderTeacher(t.full_name)).map(teacher=>{
  const state=timingCode?teacher.states[timingCode]:undefined;
  const reason=state==='LEAVE'?'Izin':timingCode&&teacher.controlling_sessions?.includes(timingCode)?'Tugas controlling':state==='BUSY'?'Sedang mengawas':state!=='FREE'?'Tidak tersedia':'';
  return {teacher,disabled:Boolean(reason),reason};
 }).sort((a,b)=>Number(a.disabled)-Number(b.disabled)||a.teacher.total-b.teacher.total||a.teacher.minutes-b.teacher.minutes||a.teacher.daily-b.teacher.daily||a.teacher.full_name.localeCompare(b.teacher.full_name)||a.teacher.id.localeCompare(b.teacher.id));
}
