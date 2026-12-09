import {formatPermissionEventCounts,type PermissionPatternStatistics} from "./permissionPatternStatistics";
export interface ManagementAnalyticsSummary {
  requestTotal: number;
  requestSubmitted: number;
  requestApproved: number;
  requestDeclined: number;
  requestCancelled: number;
  absentTeacherDays: number;
  uniqueAbsentTeachers: number;
  uniqueSubstituteTeachers: number;
  absencePeriodsTotal: number;
  teachingAbsencePeriods: number;
  freeAbsencePeriods: number;
  homeroomAbsencePeriods: number;
  coverageNeededPeriods: number;
  coverageAssignedPeriods: number;
  coverageWaitingPeriods: number;
  coverageNoSubstitutePeriods: number;
  coverageExpiredPeriods: number;
  coverageMissingPeriods: number;
  coverageRatePct: number;
  taskEligiblePeriods: number;
  taskReadyPeriods: number;
  taskMissingPeriods: number;
  taskReadinessPct: number;
}

export interface ManagementTeacherAnalyticsRow {
  teacherId: string;
  teacherName: string;
  gender: string;
  regularWeeklyJp: number;
  leaveDays: number;
  absencePeriods: number;
  teachingAbsencePeriods: number;
  freeAbsencePeriods: number;
  homeroomAbsencePeriods: number;
  substitutePeriods: number;
  taskEligiblePeriods: number;
  taskReadyPeriods: number;
  taskReadinessPct: number;
  /** V3.18 — one teacher/date/JP counts once, JP1–6 only. */
  effectiveTeachingJp?: number;
  totalLeaveJp?: number;
  effectiveTeachingDays?: number;
  totalLeaveDays?: number;
  nonSchoolDutyLeaveDays?: number;
  teachingSharePct?: number | null;
  /** Teaching share excluding SCHOOL_DUTY from leave JP. Independent of the selected absence filter. */
  nonSchoolDutyTeachingSharePct?: number | null;
  leaveSharePct?: number | null;
  permissionPatterns?: PermissionPatternStatistics | null;
  lateArrivalCount?: number | null;
  earlyDepartureCount?: number | null;
}

export interface ManagementDailyAnalyticsRow {
  date: string;
  teachingAbsencePeriods: number;
  freeAbsencePeriods: number;
  assignedCoveragePeriods: number;
  taskReadyPeriods: number;
}

export interface ManagementReasonAnalyticsRow {
  reason: string;
  requestCount: number;
  approvedPeriodCount: number;
}

export interface ManagementRequestStatusRow {
  status: string;
  count: number;
}

export interface ManagementAnalyticsPayload {
  dateStart: string;
  dateEnd: string;
  generatedAt: string;
  summary: ManagementAnalyticsSummary;
  teachers: ManagementTeacherAnalyticsRow[];
  daily: ManagementDailyAnalyticsRow[];
  reasons: ManagementReasonAnalyticsRow[];
  requestStatuses: ManagementRequestStatusRow[];
}

const numberValue = (value: unknown): number => {
  const parsed = Number(value ?? 0);
  return Number.isFinite(parsed) ? parsed : 0;
};

const clampPct = (value: unknown): number => {
  const parsed = numberValue(value);
  return Math.max(0, Math.min(100, parsed));
};

export function normalizeManagementAnalyticsPayload(raw: any): ManagementAnalyticsPayload {
  const summary = raw?.summary || {};
  return {
    dateStart: String(raw?.date_start || raw?.dateStart || ""),
    dateEnd: String(raw?.date_end || raw?.dateEnd || ""),
    generatedAt: String(raw?.generated_at || raw?.generatedAt || ""),
    summary: {
      requestTotal: numberValue(summary.request_total),
      requestSubmitted: numberValue(summary.request_submitted),
      requestApproved: numberValue(summary.request_approved),
      requestDeclined: numberValue(summary.request_declined),
      requestCancelled: numberValue(summary.request_cancelled),
      absentTeacherDays: numberValue(summary.absent_teacher_days),
      uniqueAbsentTeachers: numberValue(summary.unique_absent_teachers),
      uniqueSubstituteTeachers: numberValue(summary.unique_substitute_teachers),
      absencePeriodsTotal: numberValue(summary.absence_periods_total),
      teachingAbsencePeriods: numberValue(summary.teaching_absence_periods),
      freeAbsencePeriods: numberValue(summary.free_absence_periods),
      homeroomAbsencePeriods: numberValue(summary.homeroom_absence_periods),
      coverageNeededPeriods: numberValue(summary.coverage_needed_periods),
      coverageAssignedPeriods: numberValue(summary.coverage_assigned_periods),
      coverageWaitingPeriods: numberValue(summary.coverage_waiting_periods),
      coverageNoSubstitutePeriods: numberValue(summary.coverage_no_substitute_periods),
      coverageExpiredPeriods: numberValue(summary.coverage_expired_periods),
      coverageMissingPeriods: numberValue(summary.coverage_missing_periods),
      coverageRatePct: clampPct(summary.coverage_rate_pct),
      taskEligiblePeriods: numberValue(summary.task_eligible_periods),
      taskReadyPeriods: numberValue(summary.task_ready_periods),
      taskMissingPeriods: numberValue(summary.task_missing_periods),
      taskReadinessPct: clampPct(summary.task_readiness_pct),
    },
    teachers: Array.isArray(raw?.teachers)
      ? raw.teachers.map((row: any) => ({
          teacherId: String(row.teacher_id || ""),
          teacherName: String(row.teacher_name || ""),
          gender: String(row.gender || "UNKNOWN"),
          regularWeeklyJp: numberValue(row.regular_weekly_jp),
          leaveDays: numberValue(row.leave_days),
          absencePeriods: numberValue(row.absence_periods),
          teachingAbsencePeriods: numberValue(row.teaching_absence_periods),
          freeAbsencePeriods: numberValue(row.free_absence_periods),
          homeroomAbsencePeriods: numberValue(row.homeroom_absence_periods),
          substitutePeriods: numberValue(row.substitute_periods),
          taskEligiblePeriods: numberValue(row.task_eligible_periods),
          taskReadyPeriods: numberValue(row.task_ready_periods),
          taskReadinessPct: clampPct(row.task_readiness_pct),
        }))
      : [],
    daily: Array.isArray(raw?.daily)
      ? raw.daily.map((row: any) => ({
          date: String(row.date || ""),
          teachingAbsencePeriods: numberValue(row.teaching_absence_periods),
          freeAbsencePeriods: numberValue(row.free_absence_periods),
          assignedCoveragePeriods: numberValue(row.assigned_coverage_periods),
          taskReadyPeriods: numberValue(row.task_ready_periods),
        }))
      : [],
    reasons: Array.isArray(raw?.reasons)
      ? raw.reasons.map((row: any) => ({
          reason: String(row.reason || "Tanpa alasan"),
          requestCount: numberValue(row.request_count),
          approvedPeriodCount: numberValue(row.approved_period_count),
        }))
      : [],
    requestStatuses: Array.isArray(raw?.request_statuses)
      ? raw.request_statuses.map((row: any) => ({
          status: String(row.status || "UNKNOWN"),
          count: numberValue(row.count),
        }))
      : [],
  };
}

export function getCoverageHealthLabel(rate: number): "BAIK" | "PERLU PERHATIAN" | "KRITIS" {
  if (rate >= 95) return "BAIK";
  if (rate >= 80) return "PERLU PERHATIAN";
  return "KRITIS";
}

/**
 * Merge staff-only effective activity RPC into the existing management report.
 * Do not fake zero values if the V3.18 migration hasn't been applied yet.
 * Percentages describe the distribution of recorded instructional JP vs leave JP,
 * not time-clock verified attendance or schoolwide expected JP.
 */
export function mergeTeacherEffectiveActivity(
  base: ManagementAnalyticsPayload,
  raw: unknown,
): ManagementAnalyticsPayload {
  if (!Array.isArray(raw)) throw new Error('ANALYTICS_V318_INVALID_ACTIVITY_PAYLOAD');
  const lookup = new Map<string, {
    effectiveTeachingJp: number;
    totalLeaveJp: number;
    effectiveTeachingDays: number;
    totalLeaveDays: number;
  }>();
  for (const entry of raw) {
    if (!entry || typeof entry !== 'object' || !('teacher_id' in entry)) {
      throw new Error('ANALYTICS_V318_INVALID_ACTIVITY_ROW');
    }
    const row = entry as Record<string, unknown>;
    const id = String(row.teacher_id || '');
    if (!id || lookup.has(id) || !['effective_teaching_jp','leave_jp','effective_teaching_days','leave_days']
      .every((field) => Number.isInteger(Number(row[field])) && Number(row[field]) >= 0 && row[field] !== null && row[field] !== undefined)) {
      throw new Error('ANALYTICS_V318_INVALID_ACTIVITY_ROW');
    }
    lookup.set(id, {
      effectiveTeachingJp: Number(row.effective_teaching_jp),
      totalLeaveJp: Number(row.leave_jp),
      effectiveTeachingDays: Number(row.effective_teaching_days),
      totalLeaveDays: Number(row.leave_days),
    });
  }
  return {
    ...base,
    teachers: base.teachers.map((teacher) => {
      const activity = lookup.get(teacher.teacherId);
      if (!activity) throw new Error(`ANALYTICS_V318_TEACHER_NOT_FOUND: ${teacher.teacherId}`);
      const denominator = activity.effectiveTeachingJp + activity.totalLeaveJp;
      return {
        ...teacher,
        ...activity,
        teachingSharePct: denominator ? 100 * activity.effectiveTeachingJp / denominator : null,
        leaveSharePct: denominator ? 100 * activity.totalLeaveJp / denominator : null,
      };
    }),
  };
}


/** RC1.2: only the explicitly designated teacher placeholder is omitted from
 * per-teacher reporting. Do not suppress real teachers with similar names. */
export function isAnalyticsPlaceholderTeacher(teacherName: string): boolean {
  return teacherName.trim().replace(/\s+/g, ' ').toLocaleLowerCase('id-ID') === 'guru belum ditentukan';
}

export type ManagementAbsenceFilter = 'ALL' | 'PERSONAL' | 'SCHOOL_DUTY' | 'UNCLASSIFIED';
export interface ManagementTeacherCategoryActivity {
  teacherId: string;
  category: ManagementAbsenceFilter;
  teachingJp: number;
  otherJp: number;
  days: number;
  nonSchoolDutyDays?: number;
}

/** The V3.20 category RPC is authoritative for absence due to both school duties
 * and personal leave. V3.18 remains authoritative for teaching JP/days only.
 * `ALL` is computed server-side from unique teacher/date/JP keys rather than
 * summing category days, which could overlap on a mixed-duty date. */
export function parseManagementTeacherCategoryActivity(raw: unknown): ManagementTeacherCategoryActivity[] {
  if (!Array.isArray(raw)) throw new Error('ANALYTICS_V320_INVALID_CATEGORY_PAYLOAD');
  const keys = new Set<string>();
  return raw.map((entry) => {
    if (!entry || typeof entry !== 'object') throw new Error('ANALYTICS_V320_INVALID_CATEGORY_ROW');
    const row = entry as Record<string, unknown>;
    const teacherId = String(row.teacher_id || '');
    const category = String(row.category || '') as ManagementAbsenceFilter;
    const values = [row.teaching_jp, row.other_jp, row.days];
    const key = `${teacherId}|${category}`;
    if (!teacherId || !['ALL','PERSONAL','SCHOOL_DUTY','UNCLASSIFIED'].includes(category)
      || keys.has(key) || !values.every((v) => v !== null && v !== undefined && Number.isSafeInteger(Number(v)) && Number(v) >= 0)) {
      throw new Error('ANALYTICS_V320_INVALID_CATEGORY_ROW');
    }
    const nonDuty = row.non_school_duty_days;
    if (nonDuty !== undefined && (nonDuty === null || !Number.isSafeInteger(Number(nonDuty)) || Number(nonDuty) < 0 || (category === 'ALL' && Number(nonDuty)>Number(row.days)))) throw new Error('ANALYTICS_INVALID_NON_DUTY_DAYS');
    keys.add(key);
    return {teacherId, category, teachingJp:Number(values[0]), otherJp:Number(values[1]), days:Number(values[2]), ...(nonDuty===undefined?{}:{nonSchoolDutyDays:Number(nonDuty)})};
  });
}

/**
 * Policy metric: official school duty does not lower a teacher's teaching percentage.
 * PERSONAL and UNCLASSIFIED teaching JP remain in the denominator. The category RPC
 * already de-duplicates teacher/date/JP before grouping, preventing overlap.
 * A teacher recorded ONLY on school duty receives 100% by administrative policy,
 * NOT as evidence of classroom teaching; a teacher without any recorded JP is N/A.
 */
export function calculateNonSchoolDutyTeachingSharePct(
  effectiveTeachingJp: number,
  nonDutyLeaveJp: number,
  schoolDutyJp: number,
): number | null {
  const denominator = effectiveTeachingJp + nonDutyLeaveJp;
  if (denominator > 0) return 100 * effectiveTeachingJp / denominator;
  return schoolDutyJp > 0 ? 100 : null;
}

/** Changing category must update the table AND exported rows. */
export function selectManagementCategoryTeacherRows(
  teachers: ReadonlyArray<ManagementTeacherAnalyticsRow>,
  categoryActivity: ReadonlyArray<ManagementTeacherCategoryActivity>,
  category: ManagementAbsenceFilter,
): ManagementTeacherAnalyticsRow[] {
  const lookup = new Map(categoryActivity.map((row) => [`${row.teacherId}|${row.category}`, row]));
  return teachers.filter((teacher) => !isAnalyticsPlaceholderTeacher(teacher.teacherName))
    .flatMap((teacher) => {
      const selected = lookup.get(`${teacher.teacherId}|${category}`);
      // For a specific filter hide teachers without affected JP0/Free/teaching days.
      if (category !== 'ALL' && !selected) return [];
      const totalLeaveJp = selected?.teachingJp ?? 0;
      const totalLeaveDays = selected?.days ?? 0;
      const effective = teacher.effectiveTeachingJp;
      if (effective === undefined || !Number.isFinite(effective)) {
        throw new Error(`ANALYTICS_V318_TEACHER_ACTIVITY_MISSING: ${teacher.teacherId}`);
      }
      const denominator = effective + totalLeaveJp;
      // This column is ALWAYS computed from all classified JP, even while the
      // visible table is filtered to a particular absence type.
      const personalJp = lookup.get(`${teacher.teacherId}|PERSONAL`)?.teachingJp ?? 0;
      const unclassifiedJp = lookup.get(`${teacher.teacherId}|UNCLASSIFIED`)?.teachingJp ?? 0;
      const schoolDutyJp = lookup.get(`${teacher.teacherId}|SCHOOL_DUTY`)?.teachingJp ?? 0;
      const nonSchoolDutyTeachingSharePct = calculateNonSchoolDutyTeachingSharePct(
        effective, personalJp + unclassifiedJp, schoolDutyJp,
      );
      const all = lookup.get(`${teacher.teacherId}|ALL`);
      return [{...teacher, totalLeaveJp, totalLeaveDays, nonSchoolDutyLeaveDays: all ? all.nonSchoolDutyDays : 0,
        teachingSharePct:denominator ? effective / denominator * 100 : null,
        nonSchoolDutyTeachingSharePct,
        leaveSharePct:denominator ? totalLeaveJp / denominator * 100 : null}];
    });
}

export const teacherActivitySortKeys = [
  'name', 'effectiveTeachingJp', 'totalLeaveJp', 'effectiveTeachingDays',
  'totalLeaveDays', 'nonSchoolDutyLeaveDays', 'teachingSharePct', 'nonSchoolDutyTeachingSharePct', 'leaveSharePct', 'lateArrivalCount', 'earlyDepartureCount',
] as const;
export type TeacherActivitySortKey = typeof teacherActivitySortKeys[number];
export type TeacherActivitySortDirection = 'asc' | 'desc';

export function sortTeacherActivityRows(
  rows: ManagementTeacherAnalyticsRow[],
  key: TeacherActivitySortKey,
  direction: TeacherActivitySortDirection,
): ManagementTeacherAnalyticsRow[] {
  return [...rows].sort((a, b) => {
    if (key !== 'name') {
      const left = a[key], right = b[key];
      if (left == null && right != null) return 1;
      if (right == null && left != null) return -1;
      if (left != null && right != null && left !== right) {
        return (Number(left) - Number(right)) * (direction === 'asc' ? 1 : -1);
      }
    } else {
      const byName = a.teacherName.localeCompare(b.teacherName, 'id-ID', { sensitivity: 'base' });
      if (byName) return direction === 'asc' ? byName : -byName;
    }
    return a.teacherName.localeCompare(b.teacherName, 'id-ID', { sensitivity: 'base' });
  });
}

/** The exported CSV must disclose which absence category produced the numbers. */
export function labelTeacherCategoryCsv(csv: string, category: ManagementAbsenceFilter): string {
  const title = category === 'ALL' ? 'Semua Jenis' :
    category === 'PERSONAL' ? 'Urusan Pribadi' :
    category === 'SCHOOL_DUTY' ? 'Tugas Sekolah' : 'Belum Dikategorikan';
  const split = csv.indexOf('\n');
  const header = split >= 0 ? csv.slice(0, split) : csv;
  const content = split >= 0 ? csv.slice(split) : '';
  return header
    .replace('"Total JP Izin"', `"JP Tidak Mengajar (${title})"`)
    .replace('"Total Hari Izin"', `"Hari Terdampak (${title})"`)
    .replace('"Persentase JP Izin"', `"Persentase JP Tidak Mengajar (${title})"`) + content;
}

export function buildTeacherAnalyticsCsv(rows: ManagementTeacherAnalyticsRow[]): string {
  const headers = [
    'Guru',
    'Total JP Mengajar Efektif',
    'Total JP Izin',
    'Total Hari Mengajar Efektif',
    'Total Hari Izin',
    'Persentase JP Mengajar',
    'Persentase JP Mengajar (Non Tugas Sekolah)',
    'Total Hari Terdampak (Non Tugas Sekolah)',
    'Persentase JP Izin',
    'Izin Datang Terlambat — Total (Pribadi/Tugas)',
    'Izin Pulang Cepat — Total (Pribadi/Tugas)',
    'Hari Pola Izin Perlu Review',
  ];
  const escape = (value: unknown) => `"${String(value ?? '').replace(/"/g, '""')}"`;
  const pct = (value: number | null | undefined) => value == null ? '—' : `${value.toFixed(1)}%`;
  const lines = rows.map((row) => [
    row.teacherName,
    row.effectiveTeachingJp ?? '—',
    row.totalLeaveJp ?? '—',
    row.effectiveTeachingDays ?? '—',
    row.totalLeaveDays ?? '—',
    pct(row.teachingSharePct),
    pct(row.nonSchoolDutyTeachingSharePct),
    row.nonSchoolDutyLeaveDays ?? '—',
    pct(row.leaveSharePct),
    formatPermissionEventCounts(row.permissionPatterns?.late),
    formatPermissionEventCounts(row.permissionPatterns?.early),
    row.permissionPatterns?.reviewDays ?? '—',
  ].map(escape).join(','));
  return [headers.map(escape).join(','), ...lines].join('\n');
}
