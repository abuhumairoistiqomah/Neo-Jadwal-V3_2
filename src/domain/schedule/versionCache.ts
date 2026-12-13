/** Server versions are invalidation hints, never authorization or write locks. */
export interface ScheduleReadVersion {
  master: string;
  operational: string;
  school_date: string;
}
export const VERSION_POLL_MS = 60_000;
export const VERSION_MASTER_MAX_AGE_MS = 5 * 60_000;
export interface VersionedMasterStamp<T> {
  owner: string;
  loadedAt: number;
  rows: T;
  version: ScheduleReadVersion | null;
}
export interface SnapshotVersionStamp {
  scope: 'staff' | 'public';
  version: ScheduleReadVersion;
}
export function parseScheduleReadVersion(value: unknown): ScheduleReadVersion | null {
  if (!value || typeof value !== 'object') return null;
  const v = value as Partial<ScheduleReadVersion>;
  if (typeof v.master !== 'string' || !/^[a-f0-9]{32}$/.test(v.master)
    || typeof v.operational !== 'string' || !/^[a-f0-9]{32}$/.test(v.operational)
    || typeof v.school_date !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(v.school_date)) return null;
  return { master: v.master, operational: v.operational, school_date: v.school_date };
}
export function reusableVersionedMaster<T>(stamp: VersionedMasterStamp<T> | null, owner: string, now: number, version: ScheduleReadVersion | null, schoolDate: string): T | undefined {
  if (!stamp || !stamp.version || !version || stamp.owner !== owner || now < stamp.loadedAt
    || now - stamp.loadedAt >= VERSION_MASTER_MAX_AGE_MS || version.school_date !== schoolDate
    || stamp.version.school_date !== schoolDate || stamp.version.master !== version.master) return undefined;
  return stamp.rows;
}
export function snapshotVersionChanged(stamp: SnapshotVersionStamp | null, scope: SnapshotVersionStamp['scope'], next: ScheduleReadVersion): boolean {
  return !stamp || stamp.scope !== scope || stamp.version.master !== next.master
    || stamp.version.operational !== next.operational || stamp.version.school_date !== next.school_date;
}
/** Never auto-remount editing forms or staff analytics. */
export function canAutoRefreshVersion(scope: SnapshotVersionStamp['scope'], page: string): boolean {
  return scope === 'public' && ['jadwal-lengkap','jadwal-kelas','guru-pengampu-kelas','list-mapel','jam-kosong-individu','tabel-jam-kosong','jam-kosong-semua'].includes(page);
}
