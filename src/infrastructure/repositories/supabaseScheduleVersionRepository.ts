import { requireSupabaseClient } from '../supabase/client';
import { measureRead } from '../supabase/readPerformance';
import { parseScheduleReadVersion, type ScheduleReadVersion } from '../../domain/schedule/versionCache';

export class SupabaseScheduleVersionRepository {
  private readonly getClient: typeof requireSupabaseClient;
  constructor(getClient: typeof requireSupabaseClient = requireSupabaseClient) { this.getClient = getClient; }
  async read(): Promise<ScheduleReadVersion | null> {
    return measureRead('version:check', async () => {
      try {
        const { data, error } = await this.getClient().rpc('ejadwal_schedule_read_versions_v1');
        return error ? null : parseScheduleReadVersion(data);
      } catch { return null; }
    });
  }
}
