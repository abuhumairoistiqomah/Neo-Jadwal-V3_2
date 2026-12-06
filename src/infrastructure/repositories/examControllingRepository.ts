import {requireSupabaseClient} from '../supabase/client';
import {isExamControlDay,combineExamControlDay,type ExamControlDay,type ExamControlAvailability} from '../../domain/examControlling';
export async function readExamControlDay(event:string,date:string):Promise<ExamControlDay>{const {data,error}=await requireSupabaseClient().rpc('ejadwal_exam_control_read_v1',{p_event_id:event,p_date:date});if(error)throw new Error(error.message);if(!isExamControlDay(data,event,date))throw new Error('Invalid controlling response');return data;}
export async function writeExamControl(event:string,expected:string,date:string,id:string|null,teacher:string,session:string,area:string,archive:boolean):Promise<void>{const {error}=await requireSupabaseClient().rpc('ejadwal_exam_control_write_v1',{p_event_id:event,p_expected:expected,p_date:date,p_id:id,p_teacher:teacher,p_session:session,p_area:area,p_archive:archive});if(error)throw new Error(error.message);}

import {readExamBadalDay} from './examBadalRepository';
export async function readExamControlAvailability(event:string,date:string):Promise<ExamControlAvailability>{
 const [control,availability]=await Promise.all([readExamControlDay(event,date),readExamBadalDay(event,date)]);
 return combineExamControlDay(control,availability);
}
