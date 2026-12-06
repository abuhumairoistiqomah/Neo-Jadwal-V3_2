import {requireSupabaseClient} from '../supabase/client';
import {isEditableExamLogDay,type EditableExamLogDay} from '../../domain/examOperations';
export async function readExamLogDay(eventId:string,date:string):Promise<EditableExamLogDay>{
 const {data,error}=await requireSupabaseClient().rpc('ejadwal_exam_log_day_v1',{p_event_id:eventId,p_date:date});
 if(error)throw new Error(error.message);if(!isEditableExamLogDay(data,eventId,date))throw new Error('Invalid exam log');return data;
}
