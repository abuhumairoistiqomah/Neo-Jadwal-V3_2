import {requireSupabaseClient} from '../supabase/client';
import type {BroadcastClass,BroadcastDraft,ScheduleBroadcast} from '../../domain/schedule/scheduleBroadcast';
export async function readClassBroadcasts(name:string):Promise<ScheduleBroadcast[]>{
 const {data,error}=await requireSupabaseClient().rpc('ejadwal_parent_broadcasts_v1',{p_class_name:name});
 if(error)throw error; return (data??[]) as ScheduleBroadcast[];
}
export async function readBroadcastManagement():Promise<{classes:BroadcastClass[];broadcasts:ScheduleBroadcast[]}>{
 const {data,error}=await requireSupabaseClient().rpc('ejadwal_manage_broadcasts_v1');
 if(error)throw error; return data as {classes:BroadcastClass[];broadcasts:ScheduleBroadcast[]};
}
export async function saveBroadcast(draft:BroadcastDraft,original?:ScheduleBroadcast):Promise<void>{
 const {error}=await requireSupabaseClient().rpc('ejadwal_save_broadcast_v1',{p_id:original?.id??null,p_body:draft.body,p_expires_on:draft.expires_on,p_enabled:draft.enabled,p_class_ids:draft.class_ids,p_expected_updated_at:original?.updated_at??null});
 if(error)throw error;
}
