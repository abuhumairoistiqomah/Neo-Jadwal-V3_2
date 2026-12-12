import {SupabaseScheduleRepository} from './supabaseScheduleRepository';
import {SupabaseScheduleVersionRepository} from './supabaseScheduleVersionRepository';
import {loadApprovedLeavePeriodsForDate} from './approvedLeaveAvailabilityRepository';
import {SupabaseSubstituteConstraintRepository} from './supabaseSubstituteConstraintRepository';
import type {ApprovedLeavePeriodAvailability} from '../../domain/inval/recommendationPerformance';
/** One consistent schedule read per form refresh, not one request per dropdown. */
export async function loadTemporaryTeacherAvailability(dates:string[]){
 const versions=new SupabaseScheduleVersionRepository();const version=await versions.read();
 if(!version)throw Error('Versi jadwal tidak tersedia; periksa koneksi atau migration.');
 const [snapshot,constraints]=await Promise.all([new SupabaseScheduleRepository().loadSnapshot(),new SupabaseSubstituteConstraintRepository().listActiveConstraints()]);
 const approved:ApprovedLeavePeriodAvailability[]=[];const unique=[...new Set(dates)];
 for(let i=0;i<unique.length;i+=6)approved.push(...(await Promise.all(unique.slice(i,i+6).map(loadApprovedLeavePeriodsForDate))).flat());
 const after=await versions.read();if(!after||JSON.stringify(version)!==JSON.stringify(after))throw Error('Jadwal berubah saat diperiksa. Muat ulang ketersediaan guru.');
 return {snapshot,constraints,approved,version};
}
