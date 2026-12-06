import { useEffect, useState } from 'react';
import { getSchoolTodayISO } from '../domain/date';
import { CALENDAR_NOTICE_KEY, millisecondsUntilSchoolMidnight, noticeIsOpen, readNoticeDate, writeNoticeDate } from '../domain/dailyCalendarNotice';

function storage(): Storage | undefined {
  try { return window.localStorage; } catch { return undefined; }
}
// Also preserve the preference across component remounts if storage is blocked.
let memoryHiddenDate: string | null = null;
let useMemory = false;
function initialHiddenDate(): string | null {
  if (useMemory) return memoryHiddenDate;
  try { return window.localStorage.getItem(CALENDAR_NOTICE_KEY); } catch { return memoryHiddenDate; }
}

export function useDailyCalendarNotice() {
  const [hiddenDate, setHiddenDate] = useState(initialHiddenDate);
  const [today, setToday] = useState(() => getSchoolTodayISO());
  useEffect(() => {
    let timer: number;
    const syncClock = () => {
      window.clearTimeout(timer);
      const now = new Date();
      setToday(getSchoolTodayISO(now));
      timer = window.setTimeout(syncClock, millisecondsUntilSchoolMidnight(now) + 20);
    };
    const syncStorage = (event: StorageEvent) => {
      if (event.key !== CALENDAR_NOTICE_KEY && event.key !== null) return;
      const next = readNoticeDate(storage());
      memoryHiddenDate = next;
      useMemory = false;
      setHiddenDate(next);
      syncClock();
    };
    syncClock();
    window.addEventListener('focus', syncClock);
    document.addEventListener('visibilitychange', syncClock);
    window.addEventListener('storage', syncStorage);
    return () => {
      window.clearTimeout(timer);
      window.removeEventListener('focus', syncClock);
      document.removeEventListener('visibilitychange', syncClock);
      window.removeEventListener('storage', syncStorage);
    };
  }, []);
  const open = noticeIsOpen(hiddenDate, today);
  const toggle = () => {
    const currentDate = getSchoolTodayISO();
    const next = noticeIsOpen(hiddenDate, currentDate) ? currentDate : null;
    memoryHiddenDate = next;
    const target = storage();
    writeNoticeDate(target, next);
    useMemory = !target || readNoticeDate(target) !== next;
    setToday(currentDate);
    setHiddenDate(next);
  };
  return { open, toggle };
}
