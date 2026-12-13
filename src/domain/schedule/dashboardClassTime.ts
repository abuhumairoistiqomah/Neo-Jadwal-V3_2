import { isGrade1Or2 } from "../class";
import { isSameDay } from "../date";
import type { ScheduleItem } from "../models";

/** Time belongs to a concrete class, never merely to its grade band / JP.
 * The selected class comes from the master schedule's class list, so a strict
 * normalized identity prevents borrowing another class's timetable clock.
 */
type TimeFields = Pick<ScheduleItem, "kelas" | "mulai" | "selesai">;
type DatedTimeFields = TimeFields & { source?: string };
type MasterTimeFields = TimeFields & Pick<ScheduleItem, "hari" | "jam_ke">;

function sameClass(a: string, b: string): boolean {
  return a.trim().replace(/\s+/g, " ").toLocaleLowerCase() === b.trim().replace(/\s+/g, " ").toLocaleLowerCase();
}

function hasClock(row: TimeFields): boolean {
  return Boolean(row.mulai?.trim() && row.selesai?.trim());
}

function clock(row: TimeFields): string {
  return `${row.mulai.trim()} - ${row.selesai.trim()}`;
}

export function resolveDashboardClassTime(args: {
  className: string;
  day: string;
  period: number;
  effectiveItems: readonly DatedTimeFields[];
  schedules: readonly MasterTimeFields[];
}): string {
  const { className, day, period, effectiveItems, schedules } = args;
  const classRows = effectiveItems.filter((item) => sameClass(item.kelas, className));

  // Explicit dated lessons (including inherited clocks) own their own time.
  // They are never replaced with another class's master or a generic JP clock.
  const dated = classRows.find((item) => item.source && item.source !== "MASTER" && hasClock(item));
  if (dated) return clock(dated);

  // Retain the established special end of day for grades 1–2 on Mon–Thu.
  if (["Senin", "Selasa", "Rabu", "Kamis"].some((name) => isSameDay(day, name)) && period === 6) {
    return isGrade1Or2(className) ? "14:00 - 14:20" : "14:00 - 15:00";
  }

  // This dated projection has already resolved the correct class's master,
  // incidentals, and room/teacher overrides.
  const effective = classRows.find(hasClock);
  if (effective) return clock(effective);

  // If this period has no effective row, use only the selected class's master.
  // Never use a 'first matching JP' from a different class or grade band.
  const master = schedules.find((item) =>
    sameClass(item.kelas, className) && isSameDay(item.hari, day) && Number(item.jam_ke) === Number(period) && hasClock(item)
  );
  if (master) return clock(master);

  // With no class-specific clock data, do not fabricate a precise time using
  // a generic JP map that may belong to a different grade/day.
  return "—";
}
