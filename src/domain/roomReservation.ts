import type { JadwalInsidentalItem, KalenderAkademikItem, LogIzinItem, ScheduleItem } from "./models";
import { normalizeDay } from "./date";
import { buildEffectiveScheduleForDate, getActiveEffectiveSchedules } from "./schedule/effectiveSchedule";

/** A teacher's request to use an empty room. PENDING = waiting, ACTIVE = accepted by admin. */
export interface RoomRequest {
  id: string;
  room_id: string;
  event_date: string;
  period_start: number;
  period_end: number;
  title: string;
  organizer: string;
  class_label: string | null;
  description: string | null;
  status: "PENDING" | "ACTIVE";
  /** Admin list only: what uses the room now, or null when it is still free. */
  blocked_by?: string | null;
}

export const RESERVATION_DAYS_AHEAD = 30;

export const jpRangeLabel = (from: number, to: number) => from === to ? `JP ${from}` : `JP ${from}–${to}`;

const jakarta = (now: Date) => {
  const text = now.toLocaleString("sv-SE", { timeZone: "Asia/Jakarta" });
  return { date: text.slice(0, 10), time: text.slice(11, 16) };
};

/** End of a JP: the hour most classes have that weekday (same rule as the database). */
function jpEnd(schedules: ScheduleItem[], dayName: string, period: number): string {
  const counts = new Map<string, number>();
  for (const item of schedules) {
    const end = String(item.selesai || "").slice(0, 5);
    if (Number(item.jam_ke) !== period || normalizeDay(item.hari) !== dayName || !/^\d\d:\d\d$/.test(end)) continue;
    counts.set(end, (counts.get(end) || 0) + 1);
  }
  return [...counts].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))[0]?.[0] || "";
}

/** OPEN, or why this empty slot cannot be reserved. The database checks the same again. */
export function reservationWindow(date: string, dayName: string, period: number, schedules: ScheduleItem[], now = new Date()): "OPEN" | "PASSED" | "TOO_FAR" {
  const today = jakarta(now);
  if (date < today.date) return "PASSED";
  const end = jpEnd(schedules, dayName, period);
  if (date === today.date && end && end <= today.time) return "PASSED";
  const limit = new Date(`${today.date}T00:00:00Z`);
  limit.setUTCDate(limit.getUTCDate() + RESERVATION_DAYS_AHEAD);
  return date > limit.toISOString().slice(0, 10) ? "TOO_FAR" : "OPEN";
}

/** What this teacher really teaches on that date, per JP: used to fill the form and for the soft warning. */
export function teacherLessonsOnDate(teacher: string, input: {
  date: string; schedules: ScheduleItem[]; jadwalInsidental: JadwalInsidentalItem[];
  logs: LogIzinItem[]; kalenderAkademik: KalenderAkademikItem[];
}): Record<number, { kelas: string; mapel: string }> {
  const name = teacher.trim().toLowerCase();
  const lessons: Record<number, { kelas: string; mapel: string }> = {};
  if (!name) return lessons;
  for (const item of getActiveEffectiveSchedules(buildEffectiveScheduleForDate(input))) {
    if (!item.effectiveTeachers.some(value => value.trim().toLowerCase() === name)) continue;
    const jp = Number(item.jam_ke), found = lessons[jp];
    if (!found) lessons[jp] = { kelas: item.kelas, mapel: item.mapel };
    else if (!found.kelas.split(" + ").includes(item.kelas)) found.kelas += ` + ${item.kelas}`;
  }
  return lessons;
}

const MESSAGES: Record<string, string> = {
  SLOT_PASSED: "Jam pelajaran ini sudah lewat.",
  TOO_FAR: `Reservasi hanya bisa sampai ${RESERVATION_DAYS_AHEAD} hari ke depan.`,
  TOO_MANY_WAITING: "Guru ini sudah punya 5 permintaan yang menunggu. Tunggu jawaban admin dulu.",
  TEACHER_NOT_FOUND: "Nama guru tidak ditemukan. Pilih nama dari daftar.",
  DETAILS_INVALID: "Isi mapel atau kegiatan (3–120 huruf). Kelas dan catatan jangan terlalu panjang.",
  ROOM_NOT_FOUND: "Ruangan ini tidak aktif.",
  SLOT_INVALID: "Hari atau jam pelajaran tidak valid.",
  ALREADY_DECIDED: "Permintaan ini sudah diproses sebelumnya.",
  REQUEST_NOT_FOUND: "Permintaan ini tidak ditemukan.",
  ADMIN_OR_WAKASEK_REQUIRED: "Hanya Admin atau Wakasek yang bisa memproses permintaan ini.",
};

/** Turns a database code into a sentence a teacher understands. */
export function reservationMessage(raw: string): string {
  const taken = raw.match(/ROOM_TAKEN: ?(.*)/);
  if (taken) return `Ruangan sudah terpakai: ${taken[1]}.`;
  const code = Object.keys(MESSAGES).find(key => raw.includes(key));
  return code ? MESSAGES[code] : `Belum berhasil. Periksa internet lalu coba lagi. (${raw})`;
}
