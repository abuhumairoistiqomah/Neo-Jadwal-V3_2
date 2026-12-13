import type {ExamEditDay,EditableExamSlot} from './examMaintenance';
import type {ExamBadalDay,ExamBadalSlot,ExamBadalTeacher} from './examBadal';
import {quickAddTimingCode} from './examQuickAdd';
import {isAnalyticsPlaceholderTeacher} from './managementAnalytics';
export const samePosition=(a:Pick<EditableExamSlot,'session_code'|'room_code'|'supervisor_no'>,b:Pick<EditableExamSlot,'session_code'|'room_code'|'supervisor_no'>)=>a.session_code===b.session_code&&a.room_code===b.room_code&&(a.supervisor_no||1)===(b.supervisor_no||1);
export function sameExamSubjects(a:EditableExamSlot['subjects'],b:EditableExamSlot['subjects']):boolean {
 const normalize=(v:typeof a)=>v.map(p=>JSON.stringify([p.class_id,p.subject.trim()])).sort();
 return JSON.stringify(normalize(a))===JSON.stringify(normalize(b));
}
function overlaps(a:ExamBadalSlot,b:ExamBadalSlot){return a.session_code===b.session_code||Boolean(a.start_time&&a.end_time&&b.start_time&&b.end_time&&a.start_time<b.end_time&&b.start_time<a.end_time);}
export interface EditorTeacherChoice {teacher:ExamBadalTeacher;disabled:boolean;reason:string;swap?:ExamBadalSlot}
/** Only a single occupied original slot in the same session is eligible for swap. */
export function editorTeacherChoices(day:ExamEditDay,availability:ExamBadalDay,code:string,room:string,position:1|2,pairs:EditableExamSlot['subjects']):EditorTeacherChoice[]{
 const target=day.slots.find(s=>samePosition(s,{session_code:code,room_code:room,supervisor_no:position}));
 const current=availability.slots.find(s=>samePosition(s,{session_code:code,room_code:room,supervisor_no:position}));
 const timing=code==='HR'?code:quickAddTimingCode(day,code,room,pairs);
 const old=availability.teachers.find(t=>t.id===target?.teacher_id);
 const blocked=(t:ExamBadalTeacher|undefined,k:string|undefined)=>!t||!k||!t.states[k]||t.states[k]==='LEAVE'||t.controlling_sessions?.includes(k);
 return availability.teachers.filter(t=>!isAnalyticsPlaceholderTeacher(t.full_name)).map((teacher):EditorTeacherChoice=>{
  const result={teacher,disabled:false,reason:''};const deny=(reason:string)=>({...result,disabled:true,reason});
  if(teacher.id===target?.teacher_id)return result; // keep unchanged original selectable for subject-only edit
  if(!timing)return deny('Periksa kelas peserta dan mata pelajaran.');
  if(teacher.states[timing]==='LEAVE')return deny('Izin');
  if(teacher.controlling_sessions?.includes(timing))return deny('Tugas controlling');
  const originals=availability.slots.filter(s=>s.session_code===code&&s.original_id===teacher.id&&!samePosition(s,{session_code:code,room_code:room,supervisor_no:position}));
  if(originals.length){
   const source=originals[0],sourceTiming=source.timing_code||source.session_code;
   if(originals.length!==1||code==='HR'||source.room_code===room||!target?.teacher_id||!current||!old)return deny('Swap memerlukan dua pengawas aktif di ruangan berbeda.');
   if(source.is_badal||current.is_badal||source.waiting||current.waiting||source.effective_id!==source.original_id||current.effective_id!==target.teacher_id)return deny('Badal aktif atau izin; gunakan alur Badal.');
   if(blocked(old,sourceTiming)||blocked(old,timing)||blocked(teacher,sourceTiming))return deny('Izin atau controlling menghalangi swap.');
   if(!sameExamSubjects(target.subjects,pairs))return deny('Simpan perubahan mapel sebelum swap.');
   if(availability.slots.some(s=>!samePosition(s,source)&&!samePosition(s,current)&&((s.original_id===teacher.id||s.effective_id===teacher.id)&&overlaps(s,current)||(s.original_id===old.id||s.effective_id===old.id)&&overlaps(s,source))))return deny('Bentrok penugasan lain.');
   return {...result,swap:source};
  }
  if(current?.is_badal||current?.waiting&&target?.teacher_id||target?.teacher_id&&blocked(old,timing))return deny('Badal aktif atau izin; gunakan alur Badal.');
  if(teacher.states[timing]!=='FREE')return deny(teacher.states[timing]==='BUSY'?'Sedang mengawas':'Tidak tersedia');
  return result;
 }).sort((a,b)=>Number(a.disabled)-Number(b.disabled)||Number(Boolean(a.swap))-Number(Boolean(b.swap))||a.teacher.total-b.teacher.total||a.teacher.minutes-b.teacher.minutes||a.teacher.daily-b.teacher.daily||a.teacher.badal-b.teacher.badal||a.teacher.full_name.localeCompare(b.teacher.full_name));
}
