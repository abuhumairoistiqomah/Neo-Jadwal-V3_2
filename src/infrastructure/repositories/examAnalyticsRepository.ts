import {requireSupabaseClient} from '../supabase/client';
import {isExamAnalytics,type ExamAnalytics} from '../../domain/examAnalytics';
export async function readExamAnalytics(eventId:string,date:string|null):Promise<ExamAnalytics>{const {data,error}=await requireSupabaseClient().rpc('ejadwal_exam_analytics_v1',{p_event_id:eventId,p_date:date});if(error)throw new Error(error.message);if(!isExamAnalytics(data,eventId,date))throw new Error('Invalid exam analytics response');return data;}
