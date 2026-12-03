import {measureRead} from '../supabase/readPerformance';
import {requireSupabaseClient} from '../supabase/client';
import {parseCanonicalTeacherActivity} from '../../domain/teacherOperationalStatisticsV319';

/** Scoped V3.18 metrics; rolling deployment uses the canonical legacy RPC only when the new RPC is missing. */
export class TeacherOperationalStatisticsV319Repository {
  private readonly getClient: typeof requireSupabaseClient;
  constructor(getClient:typeof requireSupabaseClient=requireSupabaseClient) { this.getClient=getClient; }
  async load(teacherId:string,start:string,end:string) {
    if (!teacherId) throw new Error("Identitas guru tidak tersedia.");
    const client=this.getClient();
    const args={p_date_start:start,p_date_end:end};
    const {data,error}=await measureRead('analytics:effective:teacher',async()=>{
      const result=await client.rpc('ejadwal_teacher_effective_activity_v318_hf114',{...args,p_teacher_id:teacherId});
      return result.error?.code==='PGRST202' ? await client.rpc('ejadwal_teacher_effective_activity_v318',args) : result;
    });
    if(error)throw new Error(`Gagal memuat statistik JP resmi V3.18: ${error.message}`);
    return parseCanonicalTeacherActivity(data,teacherId);
  }
}
