import {sortExamRoomCodes} from '../../domain/examRoomOrder';
import {requireSupabaseClient} from '../supabase/client';
import {isExamEditDay,type ExamEditDay,type ExamMaintenanceAction} from '../../domain/examMaintenance';
export async function readExamEditDay(eventId:string,date:string):Promise<ExamEditDay>{const {data,error}=await requireSupabaseClient().rpc('ejadwal_exam_edit_day_v1',{p_event_id:eventId,p_date:date});if(error)throw new Error(error.message);if(!isExamEditDay(data)||data.supervisor_schema!==2)throw new Error('Invalid exam edit day');return {...data,rooms:sortExamRoomCodes(data.rooms)};}
export async function maintainExam(eventId:string,expected:string,action:ExamMaintenanceAction,payload:Record<string,unknown>):Promise<string>{const {data,error}=await requireSupabaseClient().rpc('ejadwal_exam_maintain_v1',{p_event_id:eventId,p_expected_updated_at:expected,p_action:action,p_data:payload});if(error)throw new Error(error.message);if(typeof data!=='string'||!Number.isFinite(Date.parse(data)))throw new Error('Invalid maintenance revision');return data;}

export async function splitExamSession(eventId:string,expected:string,date:string,code:string,times:{iStart:string;iEnd:string;aStart:string;aEnd:string},controlGroups:Record<string,'I'|'A'>,reviewed:boolean):Promise<string>{
 const {data,error}=await requireSupabaseClient().rpc('ejadwal_exam_split_editor_v1',{p_event_id:eventId,p_expected:expected,p_date:date,p_code:code,p_i_start:times.iStart,p_i_end:times.iEnd,p_a_start:times.aStart,p_a_end:times.aEnd,p_control_groups:controlGroups,p_reviewed:reviewed});
 if(error)throw new Error(error.message);if(typeof data!=='string'||!Number.isFinite(Date.parse(data)))throw new Error('Invalid split revision');return data;
}

export async function addExamSupervisor(eventId:string,expected:string,payload:Record<string,unknown>):Promise<string>{const {data,error}=await requireSupabaseClient().rpc('ejadwal_exam_add_supervisor_v1',{p_event_id:eventId,p_expected_updated_at:expected,p_data:payload});if(error)throw new Error(error.message);if(typeof data!=='string'||!Number.isFinite(Date.parse(data)))throw new Error('Invalid maintenance revision');return data;}

export async function swapExamSupervisors(eventId:string,expected:string,payload:Record<string,unknown>):Promise<string>{const {data,error}=await requireSupabaseClient().rpc('ejadwal_exam_swap_supervisors_v1',{p_event_id:eventId,p_expected_updated_at:expected,p_data:payload});if(error)throw new Error(error.message);if(typeof data!=='string'||!Number.isFinite(Date.parse(data)))throw new Error('Invalid maintenance revision');return data;}
