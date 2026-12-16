import {requireSupabaseClient} from '../supabase/client';
import {cleanHealth,type HealthAnswers,type LeaveHealthKind} from '../../domain/healthAssessment';
export interface HealthSubmission {kind:Exclude<LeaveHealthKind,''>;answers:HealthAnswers;bypass:boolean}
export interface HealthListRow {id:string;teacher_name:string;leave_date:string;documentation_status:string;leave_status:string}
export interface HealthDetail {id:string;kind:string;notes:string;answers:HealthAnswers;documentation_status:string;bypassed_at:string|null;updated_at:string;history:{actor:string|null;changed_at:string;action:string;reason:string}[]}
export interface DailyLeave {teacher_name:string;reason:string;scope:string}
async function rpc<T>(name:string,args:Record<string,unknown>={}):Promise<T>{const {data,error}=await requireSupabaseClient().rpc(name,args);if(error)throw new Error(error.message);return data as T;}
export function healthPayload(h:HealthSubmission){return {p_health_kind:h.kind,p_answers:h.bypass?{}:cleanHealth(h.answers),p_bypass:h.bypass};}
export const healthList=(search:string,from:string,to:string,status:string,offset:number)=>rpc<HealthListRow[]>('ejadwal_health_list_v1',{p_search:search,p_from:from||null,p_to:to||null,p_status:status,p_offset:offset});
export const healthDetail=(id:string|null,regular:string|null=null,exam:string|null=null)=>rpc<HealthDetail|null>('ejadwal_health_detail_v1',{p_id:id,p_regular:regular,p_exam:exam});
export const healthEdit=(id:string,answers:HealthAnswers,reason:string,expected:string)=>rpc<HealthDetail>('ejadwal_health_edit_v1',{p_id:id,p_answers:cleanHealth(answers),p_reason:reason,p_expected:expected});
export const healthReminder=(name:string,date:string)=>rpc<boolean>('ejadwal_health_reminder_v1',{p_teacher_name:name,p_date:date});
export const dailyLeave=()=>rpc<DailyLeave[]>('ejadwal_daily_leave_v1');
export const claimDailyLeave=()=>rpc<boolean>('ejadwal_daily_leave_claim_v1');
export interface HealthSummary {request_id:string;kind:string;notes:string;documentation_status:string;symptoms:string[]|null;severity:string|null;medical:string|null;return_estimate:string|null}
export const healthSummaries=(ids:string[],exam=false)=>rpc<HealthSummary[]>('ejadwal_health_approval_summary_v1',{p_ids:ids,p_exam:exam});
