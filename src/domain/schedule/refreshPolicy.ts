/** A brief reuse window for the stable portion of an authenticated snapshot.
 * Operational tables are always read again. No persistent storage or sliding TTL.
 */
export const MASTER_REUSE_MS = 30_000;
export interface MasterReuseStamp<T> {
  owner: string;
  loadedAt: number;
  rows: T;
}
export function reusableMaster<T>(stamp: MasterReuseStamp<T> | null, owner: string, now: number): T | undefined {
  if (!stamp || stamp.owner !== owner || now < stamp.loadedAt || now - stamp.loadedAt >= MASTER_REUSE_MS) return undefined;
  return stamp.rows;
}
