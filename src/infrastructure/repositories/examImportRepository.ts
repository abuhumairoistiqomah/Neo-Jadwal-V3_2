import { requireSupabaseClient } from '../supabase/client';
import { fetchAllSupabasePages } from '../supabase/pagination';
import type { ExamImportMaster } from '../../domain/examMatrixImport';
import type { ScheduleImportTeacherMaster,ScheduleImportClassMaster,ScheduleImportTeacherAlias } from '../../domain/scheduleImport';
/** Only invoked by the importer after a file/TSV is selected. Uses existing staff RLS. */
export async function loadExamImportMaster():Promise<ExamImportMaster>{
  const client=requireSupabaseClient();
  const [teachers,classes,aliases]=await Promise.all([
    fetchAllSupabasePages<ScheduleImportTeacherMaster>((from,to)=>client.from('teachers').select('id,full_name,short_name,legacy_name,is_active').eq('is_active',true).order('id').range(from,to),'Exam teachers'),
    fetchAllSupabasePages<ScheduleImportClassMaster>((from,to)=>client.from('classes').select('id,code,display_name,gender,is_active').eq('is_active',true).is('active_from',null).order('id').range(from,to),'Exam classes'),
    fetchAllSupabasePages<ScheduleImportTeacherAlias>((from,to)=>client.from('schedule_teacher_aliases').select('alias,teacher_id').order('alias').order('teacher_id').range(from,to),'Exam aliases'),
  ]);
  if(!teachers.length||!classes.length)throw new Error('Active teacher/class master unavailable.');
  return {teachers,classes,aliases};
}
