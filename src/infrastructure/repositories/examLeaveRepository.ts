import {requireSupabaseClient} from '../supabase/client';
import {isExamLeaveRecords,type ExamLeaveInput,type ExamLeaveRecord,type ExamLeaveDecision} from '../../domain/examLeave';
export async function submitExamLeave(input:ExamLeaveInput):Promise<string>{const {data,error}=await requireSupabaseClient().rpc('ejadwal_submit_exam_leave_v1',{p_event_id:input.eventId,p_teacher_id:input.teacherId,p_date:input.date,p_sessions:input.sessions,p_category:input.category,p_reason:input.reason});if(error)throw new Error(error.message);if(typeof data!=='string'||!data)throw new Error('Invalid exam leave receipt');return data;}
export async function listExamLeave(eventId:string,offset:number,includePast=false):Promise<ExamLeaveRecord[]>{const {data,error}=await requireSupabaseClient().rpc('ejadwal_list_exam_leave_v2',{p_event_id:eventId,p_offset:offset,p_include_past:includePast});if(error)throw new Error(error.message);if(!isExamLeaveRecords(data))throw new Error('Invalid exam leave response');return data;}
export async function decideExamLeave(id:string,decision:ExamLeaveDecision,note:string):Promise<void>{const {error}=await requireSupabaseClient().rpc('ejadwal_decide_exam_leave_v1',{p_id:id,p_decision:decision,p_note:note});if(error)throw new Error(error.message);}

import {isExamPublicLeaveStatus,type ExamPublicLeaveStatus,isExamLeaveWAReceipt,type ExamLeaveWAReceipt} from '../../domain/examLeave';
export async function readExamLeaveStatus(eventId:string,teacherId:string,date:string):Promise<ExamPublicLeaveStatus>{
 const {data,error}=await requireSupabaseClient().rpc('ejadwal_exam_public_leave_status_v1',{p_event_id:eventId,p_teacher_id:teacherId,p_date:date});
 if(error)throw new Error(error.message);if(!isExamPublicLeaveStatus(data))throw new Error('Invalid exam leave status');return data;
}
export async function submitExamLeaveWA(input:ExamLeaveInput):Promise<ExamLeaveWAReceipt>{
 const {data,error}=await requireSupabaseClient().rpc('ejadwal_submit_exam_leave_wa_v1',{p_event_id:input.eventId,p_teacher_id:input.teacherId,p_date:input.date,p_sessions:input.sessions,p_category:input.category,p_reason:input.reason});
 if(error)throw new Error(error.message);if(!isExamLeaveWAReceipt(data))throw new Error('Invalid exam leave receipt');return data;
}

import {healthPayload,type HealthSubmission} from './healthRepository';
export async function submitHealthExamLeave(input:ExamLeaveInput,notes:string,health:HealthSubmission,staff:boolean):Promise<ExamLeaveWAReceipt|{status:'PENDING'|'APPROVED';date:string;reused:boolean}>{
 const {data,error}=await requireSupabaseClient().rpc('ejadwal_submit_health_exam_leave_v1',{p_event_id:input.eventId,p_teacher_id:input.teacherId,p_date:input.date,p_sessions:input.sessions,p_category:input.category,p_reason:input.reason,p_notes:notes,...healthPayload(health),p_staff:staff});
 if(error)throw new Error(error.message);if(!staff&&!isExamLeaveWAReceipt(data))throw new Error('Invalid exam leave receipt');if(staff&&(!data||!['PENDING','APPROVED'].includes(data.status)))throw new Error('Invalid staff receipt');return data;
}
