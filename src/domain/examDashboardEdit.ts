import type {ExamBadalDay} from './examBadal';
import type {ExamEditDay} from './examMaintenance';
import {examTimingCode,type ExamReadSlot,type PublicExamEvent} from './examSchedule';
import {samePosition} from './examEditorSwap';

export interface ExamDashboardEditTarget {date:string;session_code:string;timing_code:string;room_code:string;supervisor_no:1|2;teacherId:string}
/** Only real, occupied master supervision slots may be edited from a teacher dashboard. */
export function dashboardEditTarget(isAdmin:boolean,teacherDashboard:boolean,event:PublicExamEvent|undefined,teacherId:string,row:ExamReadSlot):ExamDashboardEditTarget|null {
 if(!isAdmin||!teacherDashboard||event?.status!=='PUBLISHED'||!teacherId||row.teacher_id!==teacherId||row.exam_date<event.date_start||row.exam_date>event.date_end||row.duty_kind==='CONTROLLING'||row.session_code==='HR'||row.is_badal||row.leave_approved||(row.original_teacher_id&&row.original_teacher_id!==teacherId))return null;
 return {date:row.exam_date,session_code:row.session_code,timing_code:examTimingCode(row),room_code:row.room_code,supervisor_no:row.supervisor_no||1,teacherId};
}
/** Revalidate the displayed identity against fresh, same-revision staff reads. Fail closed. */
export function dashboardEditStillValid(target:ExamDashboardEditTarget,day:ExamEditDay,availability:ExamBadalDay):boolean {
 const slot=day.slots.find(s=>samePosition(s,target));
 const effective=availability.slots.find(s=>samePosition(s,target));
 const owner=availability.teachers.find(t=>t.id===target.teacherId);
 return day.updated_at===availability.updated_at&&day.sessions.some(s=>s.exam_date===target.date&&s.session_code===target.session_code)&&slot?.teacher_id===target.teacherId&&Boolean(slot.subjects.length)&&effective?.original_id===target.teacherId&&effective.effective_id===target.teacherId&&!effective.is_badal&&!effective.waiting&&examTimingCode(effective)===target.timing_code&&owner?.states[target.timing_code]==='BUSY';
}
