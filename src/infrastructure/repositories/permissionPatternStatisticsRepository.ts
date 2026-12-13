import {measureRead} from '../supabase/readPerformance';
import {requireSupabaseClient} from '../supabase/client';
import {getErrorMessage} from '../../domain/errorMessage';
import {parsePermissionPatternStatistics,type PermissionPatternStatistics} from '../../domain/permissionPatternStatistics';

export type PermissionPatternResult = {rows:Record<string,PermissionPatternStatistics>|null; error:string};
/** New metrics fail independently. Never treat missing RPC/failed fetch as zero. */
export async function loadPermissionPatternStatistics(start:string,end:string,teacherId:string|null=null,getClient:typeof requireSupabaseClient=requireSupabaseClient):Promise<PermissionPatternResult> {
  try {
    const client=getClient();
    const args={p_date_start:start,p_date_end:end,p_teacher_id:teacherId};
    const {data,error}=await measureRead(teacherId ? 'analytics:permission:teacher' : 'analytics:permission:all',async()=>{
      const result=await client.rpc('ejadwal_permission_pattern_statistics_v2',args);
      return result.error?.code==='PGRST202' ? await client.rpc('ejadwal_permission_pattern_statistics_v1',args) : result;
    });
    if(error) throw new Error(getErrorMessage(error,'RPC statistik pola izin gagal dimuat.'));
    return {rows:parsePermissionPatternStatistics(data),error:''};
  } catch(e) {
    return {rows:null,error:getErrorMessage(e,'Statistik pola izin tidak tersedia. Pastikan SQL HF10.3-06 sudah dipasang.')};
  }
}
