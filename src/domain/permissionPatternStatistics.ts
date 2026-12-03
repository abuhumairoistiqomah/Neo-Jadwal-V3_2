/** Approved permission events, not physical attendance. Counts are mutually exclusive. */
export interface PermissionEventCounts { total:number; personal:number; duty:number; other:number }
export interface PermissionPatternStatistics {
  late:PermissionEventCounts;
  early:PermissionEventCounts;
  reviewDays:number;
}
export const emptyPermissionPatternStatistics = ():PermissionPatternStatistics => ({
  late:{total:0,personal:0,duty:0,other:0}, early:{total:0,personal:0,duty:0,other:0}, reviewDays:0,
});
export function formatPermissionEventCounts(counts:PermissionEventCounts | null | undefined):string {
  if (!counts) return '—';
  return `${counts.total} (${counts.personal}/${counts.duty})${counts.other ? ` · Lain: ${counts.other}` : ''}`;
}
export function parsePermissionPatternStatistics(raw:unknown):Record<string,PermissionPatternStatistics> {
  const rows = (raw as {rows?:unknown} | null)?.rows;
  if (!Array.isArray(rows)) throw new Error('Respons statistik pola izin tidak valid.');
  const result:Record<string,PermissionPatternStatistics> = Object.create(null);
  const count = (value:unknown) => {
    if (typeof value !== 'number' || !Number.isSafeInteger(value) || value<0) throw new Error('Jumlah statistik pola izin tidak valid.');
    return value;
  };
  for (const row of rows) {
    if (!row || typeof row.teacher_id !== 'string' || !row.teacher_id || result[row.teacher_id]) throw new Error('Identitas statistik pola izin tidak valid/duplikat.');
    const events = (key:'late'|'early'):PermissionEventCounts => {
      const counts = {total:count(row[`${key}_total`]),personal:count(row[`${key}_personal`]),duty:count(row[`${key}_duty`]),other:count(row[`${key}_other`])};
      if (counts.total!==counts.personal+counts.duty+counts.other) throw new Error('Rincian statistik pola izin tidak sesuai total.');
      return counts;
    };
    result[row.teacher_id] = {late:events('late'),early:events('early'),reviewDays:count(row.review_days)};
  }
  return result;
}
