import {compareExamRoomCodes,sortExamRoomCodes} from '../../domain/examRoomOrder';
import {requireSupabaseClient} from '../supabase/client';
import {hasExamFilter,isExamDirectory,isExamReadSlots,isPublicExamEvents,type ExamReadFilter,type ExamDirectory,type ExamReadSlot,type PublicExamEvent} from '../../domain/examSchedule';
let contextFlight:Promise<PublicExamEvent[]>|null=null;
export function readExamContext():Promise<PublicExamEvent[]>{
 if(contextFlight)return contextFlight;
 contextFlight=(async()=>{const {data,error}=await requireSupabaseClient().rpc('ejadwal_public_exam_context_v1');if(error)throw new Error(error.message);if(!isPublicExamEvents(data))throw new Error('Invalid exam context');return data;})().finally(()=>{contextFlight=null;});return contextFlight;
}
export async function readExamDirectory(eventId:string):Promise<ExamDirectory>{const {data,error}=await requireSupabaseClient().rpc('ejadwal_public_exam_directory_v1',{p_event_id:eventId});if(error)throw new Error(error.message);if(!isExamDirectory(data))throw new Error('Invalid exam directory');return {...data,rooms:sortExamRoomCodes(data.rooms)};}
export async function readExamSchedule(eventId:string,filter:ExamReadFilter):Promise<ExamReadSlot[]>{if(!hasExamFilter(filter))throw new Error('Exam schedule filter required');const {data,error}=await requireSupabaseClient().rpc('ejadwal_public_exam_schedule_v1',{p_event_id:eventId,p_date:filter.date,p_teacher:filter.teacher,p_class:filter.classId,p_room:filter.room});if(error)throw new Error(error.message);if(!isExamReadSlots(data))throw new Error('Invalid exam schedule');return [...data].sort((a,b)=>a.exam_date.localeCompare(b.exam_date)||a.start_time.localeCompare(b.start_time)||compareExamRoomCodes(a.room_code,b.room_code)||(a.control_id||'').localeCompare(b.control_id||''));}
export async function publishExam(eventId:string,expected:string,reviewed:boolean):Promise<void>{const {error}=await requireSupabaseClient().rpc('ejadwal_publish_exam_v1',{p_event_id:eventId,p_expected_updated_at:expected,p_reviewed:reviewed});if(error)throw new Error(error.message);}
