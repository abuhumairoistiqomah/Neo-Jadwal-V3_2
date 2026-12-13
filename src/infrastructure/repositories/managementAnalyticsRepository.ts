import {measureRead} from "../supabase/readPerformance";
import {loadPermissionPatternStatistics} from "./permissionPatternStatisticsRepository";
import {emptyPermissionPatternStatistics} from "../../domain/permissionPatternStatistics";
import { mergeTeacherEffectiveActivity, normalizeManagementAnalyticsPayload, type ManagementAnalyticsPayload, parseManagementTeacherCategoryActivity, type ManagementTeacherCategoryActivity } from "../../domain/managementAnalytics";
import { requireSupabaseClient } from "../supabase/client";
import { getErrorMessage } from "../../domain/errorMessage";

export class ManagementAnalyticsRepository {
  private readonly getClient: typeof requireSupabaseClient;
  constructor(getClient:typeof requireSupabaseClient=requireSupabaseClient) { this.getClient=getClient; }
  async load(dateStart: string, dateEnd: string): Promise<ManagementAnalyticsPayload & { categoryActivity: ManagementTeacherCategoryActivity[]; permissionPatternError:string }> {
    const client = this.getClient();
    const [baseResult, activityResult, categoryActivityResult, patterns] = await Promise.all([
      measureRead("analytics:base", async () => await client.rpc("ejadwal_management_analytics_v1", { p_date_start: dateStart, p_date_end: dateEnd })),
      measureRead("analytics:effective:all", async () => {
        const args = { p_date_start: dateStart, p_date_end: dateEnd };
        const result = await client.rpc("ejadwal_teacher_effective_activity_v318_hf114", {...args, p_teacher_id:null});
        return result.error?.code === "PGRST202" ? await client.rpc("ejadwal_teacher_effective_activity_v318", args) : result;
      }),
      measureRead("analytics:category-activity", async () => await client.rpc("ejadwal_leave_category_teacher_activity_v320", { p_date_start: dateStart, p_date_end: dateEnd })),
      loadPermissionPatternStatistics(dateStart,dateEnd,null,this.getClient),
    ]);
    if (baseResult.error) throw new Error(getErrorMessage(baseResult.error, "Analytics Supabase gagal dimuat."));
    if (activityResult.error) throw new Error(
      `Metrik V3.18 belum tersedia. Pastikan migration 202610190001 telah berjalan: ${getErrorMessage(activityResult.error, "RPC gagal dimuat.")}`,
    );
    if (categoryActivityResult.error) throw new Error(
      `Kategori guru V3.20 RC1.2 belum tersedia. Jalankan migration RC1.2: ${getErrorMessage(categoryActivityResult.error, "RPC gagal dimuat.")}`,
    );
    const categoryActivity = parseManagementTeacherCategoryActivity(categoryActivityResult.data);
    if (categoryActivity.some(row=>row.nonSchoolDutyDays===undefined)) throw new Error('EX-RC.2: migration analytics hari izin ujian belum terpasang.');
    const base = mergeTeacherEffectiveActivity(normalizeManagementAnalyticsPayload(baseResult.data || {}), activityResult.data);
    return {
      ...base,
      permissionPatternError:patterns.error,
      teachers:base.teachers.map(row=>{
        const permissionPatterns = patterns.rows ? (patterns.rows[row.teacherId] ?? emptyPermissionPatternStatistics()) : null;
        return {...row,permissionPatterns,lateArrivalCount:permissionPatterns?.late.total ?? null,earlyDepartureCount:permissionPatterns?.early.total ?? null};
      }),
      categoryActivity,
    };
  }
}
