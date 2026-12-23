/** No-JP leave is a calendar-day presence record, never a fabricated JP. */
export type AttendanceLeave = { startTime: string | null; endTime: string | null };

export function validAttendanceLeave(scope: 'FULL_DAY' | 'PARTIAL', attendance: AttendanceLeave): boolean {
  if (scope === 'FULL_DAY') return attendance.startTime === null && attendance.endTime === null;
  if (scope !== 'PARTIAL') return false;
  const time = /^(?:[01]\d|2[0-3]):[0-5]\d$/;
  return typeof attendance.startTime === 'string' && typeof attendance.endTime === 'string'
    && time.test(attendance.startTime) && time.test(attendance.endTime)
    && attendance.startTime < attendance.endTime;
}

export function attendanceLeaveLabel(scope: string, start?: string | null, end?: string | null): string {
  return scope === 'FULL_DAY' ? 'Sehari penuh • tanpa JP'
    : start && end ? `${start.slice(0,5)}–${end.slice(0,5)} WIB • tanpa JP` : 'Sebagian hari • tanpa JP';
}
