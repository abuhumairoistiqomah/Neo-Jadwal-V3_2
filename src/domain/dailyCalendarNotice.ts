import { getSchoolTodayISO } from './date';

export const CALENDAR_NOTICE_KEY = 'neo_jadwal_calendar_notice_hidden_school_date_v1';
export type NoticeStorage = Pick<Storage, 'getItem' | 'setItem' | 'removeItem'>;

export function readNoticeDate(storage: NoticeStorage | undefined): string | null {
  try { return storage?.getItem(CALENDAR_NOTICE_KEY) ?? null; } catch { return null; }
}
export function writeNoticeDate(storage: NoticeStorage | undefined, date: string | null): void {
  try {
    if (date === null) storage?.removeItem(CALENDAR_NOTICE_KEY);
    else storage?.setItem(CALENDAR_NOTICE_KEY, date);
  } catch { /* Presentation preference must never block scheduling. */ }
}
export function noticeIsOpen(hiddenDate: string | null, today: string): boolean {
  return hiddenDate !== today;
}
/** Jakarta is UTC+07:00 year-round. Use the school date, not the device date. */
export function millisecondsUntilSchoolMidnight(now: Date = new Date()): number {
  const today = getSchoolTodayISO(now);
  return Math.max(1, Date.parse(`${today}T00:00:00+07:00`) + 86_400_000 - now.getTime());
}
