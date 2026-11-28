/**
 * HF10 — Bulk "Aturan Guru Badal".
 * Pure helpers used by the Input Massal preview. The authoritative check runs
 * again inside ejadwal_bulk_save_substitute_constraints_v1 (same overlap rule).
 */

export type RestrictionKind = "DATE" | "WEEKLY";
export type BulkConflictMode = "STRICT" | "SKIP" | "OVERWRITE";

export interface RestrictionWindow {
  constraint_type: RestrictionKind;
  specific_date: string | null;
  day_of_week: number | null;
  valid_from: string | null;
  valid_until: string | null;
  period_start: number;
  period_end: number;
}

export interface ExistingRestriction extends RestrictionWindow {
  id: string;
  teacher_id: string;
  reason: string;
  is_active: boolean;
  deleted_at?: string | null;
  requires_badal?: boolean;
  blocks_normal_teaching?: boolean;
}

export interface BulkRestrictionDraft {
  kind: RestrictionKind;
  specificDate?: string | null;
  dayOfWeek?: number | null;
  validFrom?: string | null;
  validUntil?: string | null;
  periodStart: number;
  periodEnd: number;
  reason: string;
  overrideAllowed?: boolean;
  blocksNormalTeaching?: boolean;
  requiresBadal?: boolean;
}

export interface BulkTeacherOption {
  id: string;
  full_name: string;
  gender?: string | null;
  levels_text?: string | null;
  subject_cluster?: string | null;
}

/** ISO weekday (Monday=1 … Sunday=7) of a YYYY-MM-DD date, timezone-independent. */
export function isoWeekday(date: string): number {
  const day = new Date(`${date}T00:00:00Z`).getUTCDay();
  return day === 0 ? 7 : day;
}

const inWindow = (date: string, from: string | null, until: string | null) =>
  (!from || date >= from) && (!until || date <= until);

/** Mirror of SQL ejadwal_substitute_rules_overlap_v1. */
export function restrictionsOverlap(a: RestrictionWindow, b: RestrictionWindow): boolean {
  if (!(a.period_start <= b.period_end && b.period_start <= a.period_end)) return false;
  if (a.constraint_type === "DATE" && b.constraint_type === "DATE") {
    return Boolean(a.specific_date) && a.specific_date === b.specific_date;
  }
  if (a.constraint_type === "DATE" || b.constraint_type === "DATE") {
    const dated = a.constraint_type === "DATE" ? a : b;
    const weekly = a.constraint_type === "DATE" ? b : a;
    const date = dated.specific_date;
    if (!date) return false;
    return (weekly.day_of_week == null || weekly.day_of_week === isoWeekday(date))
      && inWindow(date, weekly.valid_from, weekly.valid_until);
  }
  return (a.day_of_week == null || b.day_of_week == null || a.day_of_week === b.day_of_week)
    && (!a.valid_from || !b.valid_until || a.valid_from <= b.valid_until)
    && (!b.valid_from || !a.valid_until || b.valid_from <= a.valid_until);
}

export function draftToWindow(draft: BulkRestrictionDraft): RestrictionWindow {
  const dated = draft.kind === "DATE";
  return {
    constraint_type: draft.kind,
    specific_date: dated ? draft.specificDate || null : null,
    day_of_week: dated ? null : draft.dayOfWeek ?? null,
    valid_from: dated ? null : draft.validFrom || null,
    valid_until: dated ? null : draft.validUntil || null,
    period_start: Number(draft.periodStart),
    period_end: Number(draft.periodEnd),
  };
}

/** Returns a human-readable problem, or null when the draft is valid. */
export function validateBulkDraft(draft: BulkRestrictionDraft, teacherCount: number): string | null {
  if (teacherCount < 1) return "Centang minimal satu guru.";
  if (!draft.reason.trim()) return "Alasan / Kegiatan wajib diisi.";
  if (draft.periodEnd < draft.periodStart) return "JP Selesai tidak boleh lebih kecil dari JP Mulai.";
  if (draft.kind === "DATE" && !draft.specificDate) return "Tanggal wajib diisi untuk aturan Tanggal Tertentu.";
  if (draft.kind === "WEEKLY" && draft.validFrom && draft.validUntil && draft.validUntil < draft.validFrom) {
    return "Tanggal akhir berlaku tidak boleh sebelum tanggal mulai.";
  }
  return null;
}

export interface BulkPreviewRow {
  teacherId: string;
  teacherName: string;
  conflicts: ExistingRestriction[];
}

export function previewBulkRestrictions(
  teacherIds: ReadonlyArray<string>,
  teachers: ReadonlyArray<BulkTeacherOption>,
  existing: ReadonlyArray<ExistingRestriction>,
  draft: BulkRestrictionDraft,
): BulkPreviewRow[] {
  const target = draftToWindow(draft);
  const byId = new Map(teachers.map((teacher) => [teacher.id, teacher]));
  return Array.from(new Set<string>(teacherIds))
    .map((teacherId) => ({
      teacherId,
      teacherName: byId.get(teacherId)?.full_name || teacherId,
      conflicts: existing.filter((rule) => rule.teacher_id === teacherId && rule.is_active && !rule.deleted_at
        && restrictionsOverlap(target, rule)),
    }))
    .sort((a, b) => a.teacherName.localeCompare(b.teacherName, "id-ID", { sensitivity: "base" }));
}

/** Splits free-text "SD, SMP" / "SMP-SMA" level fields into normalized tokens. */
export function teacherLevels(teacher: BulkTeacherOption): string[] {
  return String(teacher.levels_text || "").toUpperCase().split(/[^A-Z0-9]+/).filter((token) => ["SD", "SMP", "SMA"].includes(token));
}

export interface BulkTeacherFilter {
  query: string;
  gender: "ALL" | "IKHWAN" | "AKHWAT";
  level: "ALL" | "SD" | "SMP" | "SMA";
  cluster: string; // "ALL" or exact subject_cluster
}

export function filterBulkTeachers(teachers: ReadonlyArray<BulkTeacherOption>, filter: BulkTeacherFilter): BulkTeacherOption[] {
  const query = filter.query.trim().toLocaleLowerCase("id-ID");
  return teachers.filter((teacher) =>
    (!query || teacher.full_name.toLocaleLowerCase("id-ID").includes(query))
    && (filter.gender === "ALL" || String(teacher.gender || "").toUpperCase() === filter.gender)
    && (filter.level === "ALL" || teacherLevels(teacher).includes(filter.level))
    && (filter.cluster === "ALL" || String(teacher.subject_cluster || "").trim() === filter.cluster));
}

export interface BulkBatchSummary {
  batchId: string;
  reason: string;
  window: RestrictionWindow;
  total: number;
  active: number;
}

/** Groups rows by batch_id (only batches that still have a non-deleted row). */
export function summarizeBulkBatches(rows: ReadonlyArray<ExistingRestriction & { batch_id?: string | null }>): BulkBatchSummary[] {
  const groups = new Map<string, BulkBatchSummary>();
  for (const row of rows) {
    if (!row.batch_id || row.deleted_at) continue;
    const group = groups.get(row.batch_id) || { batchId: row.batch_id, reason: row.reason, window: row, total: 0, active: 0 };
    group.total += 1;
    if (row.is_active) group.active += 1;
    groups.set(row.batch_id, group);
  }
  return Array.from(groups.values()).sort((a, b) => b.active - a.active || a.reason.localeCompare(b.reason, "id-ID"));
}
