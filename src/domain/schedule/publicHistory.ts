import { addEducationDays } from "../educationCalendar";

/** A visitor opens with this many past days plus everything upcoming. */
export const PUBLIC_RECENT_DAYS = 14;
/** When an older date is shown, load this many extra days so the next click back is instant. */
const OLDER_EXTRA_DAYS = 28;

export function recentHistoryStart(today: string): string {
  return addEducationDays(today, -PUBLIC_RECENT_DAYS);
}

/** Start date to load when a page shows `date`; null when that date is already loaded. */
export function olderHistoryStart(date: string, loadedFrom: string | null): string | null {
  // A year before 2000 only occurs while someone is still typing it in a date field.
  if (!loadedFrom || date >= loadedFrom || date < "2000-01-01") return null;
  return addEducationDays(date, -OLDER_EXTRA_DAYS);
}
