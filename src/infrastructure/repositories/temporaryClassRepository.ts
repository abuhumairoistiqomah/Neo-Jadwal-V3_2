import { requireSupabaseClient } from '../supabase/client';
import type { TemporaryGender,TemporarySlot } from '../../domain/schedule/temporaryClasses';
import type { ScheduleReadVersion } from '../../domain/schedule/versionCache';
export async function saveTemporaryClass(input:{name:string;gender:TemporaryGender;start:string;end:string;rows:TemporarySlot[];version:ScheduleReadVersion}):Promise<{class_id:string;display_name:string;inserted:number}>{
 const {data,error}=await requireSupabaseClient().rpc('ejadwal_create_temporary_class_v1',{p_name:input.name,p_gender:input.gender,p_from:input.start,p_until:input.end,p_rows:input.rows,p_version:input.version});
 if(error)throw Error(error.message);return data as {class_id:string;display_name:string;inserted:number};
}

/** All classes are committed together or rolled back together. */
export async function importTemporaryClasses(classes:import('../../domain/schedule/temporaryClassImport').TemporaryImportClass[],version:ScheduleReadVersion):Promise<{classes:number;inserted:number}>{
 const {data,error}=await requireSupabaseClient().rpc('ejadwal_import_temporary_classes_v1',{p_classes:classes,p_version:version});
 if(error)throw Error(error.message);return data as {classes:number;inserted:number};
}
