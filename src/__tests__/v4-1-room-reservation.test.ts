import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import { reservationMessage, reservationWindow, teacherLessonsOnDate } from "../domain/roomReservation";
import type { ScheduleItem } from "../domain/models";

const read = (path: string) => fs.readFileSync(new URL(`../../${path}`, import.meta.url), "utf8").replace(/\r\n/g, "\n");
const row = (extra: Partial<ScheduleItem>): ScheduleItem => ({
  id: Math.random().toString(), kelas: "7A", hari: "Senin", jam_ke: 1, mulai: "07:40", selesai: "08:40", mapel: "Science",
  guru1: "Guru A", guru2: "", guru3: "", guru4: "", guru5: "", guru6: "", kelasgabung: "Tidak", ruangan: "", ...extra,
} as ScheduleItem);

test("a slot can be reserved until its JP ends and up to 30 days ahead, in Jakarta time", () => {
  const schedules = [row({}), row({ kelas: "7B" }), row({ kelas: "1A", selesai: "08:10" })];
  const at = (iso: string) => new Date(iso);
  assert.equal(reservationWindow("2027-01-04", "Senin", 1, schedules, at("2027-01-04T01:39:00Z")), "OPEN");   // 08:39
  assert.equal(reservationWindow("2027-01-04", "Senin", 1, schedules, at("2027-01-04T01:40:00Z")), "PASSED"); // 08:40
  assert.equal(reservationWindow("2027-01-01", "Jumat", 1, schedules, at("2027-01-04T01:00:00Z")), "PASSED");
  assert.equal(reservationWindow("2027-02-03", "Rabu", 1, schedules, at("2027-01-04T01:00:00Z")), "OPEN");
  assert.equal(reservationWindow("2027-02-04", "Kamis", 1, schedules, at("2027-01-04T01:00:00Z")), "TOO_FAR");
  // 23:30 UTC on Sunday is already Monday morning in Jakarta.
  assert.equal(reservationWindow("2027-01-03", "Minggu", 1, schedules, at("2027-01-03T23:30:00Z")), "PASSED");
});

test("the form is filled from the teacher's real lessons, including badal and calendar changes", () => {
  const schedules = [row({}), row({ kelas: "7B" }), row({ jam_ke: 2, guru1: "Guru B", mapel: "Math" })];
  const input = { date: "2027-01-04", schedules, jadwalInsidental: [], logs: [], kalenderAkademik: [] };
  assert.deepEqual(teacherLessonsOnDate(" guru a ", input), { 1: { kelas: "7A + 7B", mapel: "Science" } });
  assert.deepEqual(teacherLessonsOnDate("", input), {});
  const logs = [{ id: "l", tanggal: "2027-01-04", kelas: "7A", jam_ke: 2, mapel: "Math", guru_izin: "Guru B", guru_pengganti: "Guru A", alasan: "Izin" }] as never;
  assert.equal(teacherLessonsOnDate("Guru A", { ...input, logs })[2]?.mapel, "Math");
  const kalenderAkademik = [{ id: "k", tanggal_mulai: "2027-01-04", tanggal_selesai: "2027-01-04", nama_kegiatan: "Libur", tipe: "Libur", cakupan: "Semua", status: "Aktif" }] as never;
  assert.deepEqual(teacherLessonsOnDate("Guru A", { ...input, kalenderAkademik }), {});
});

test("database codes become plain sentences", () => {
  assert.equal(reservationMessage("ROOM_TAKEN: 7A JP 2 Math"), "Ruangan sudah terpakai: 7A JP 2 Math.");
  assert.match(reservationMessage("SLOT_PASSED"), /sudah lewat/);
  assert.match(reservationMessage("Failed to fetch"), /Periksa internet/);
});

test("the soft warning never blocks sending", () => {
  const form = read("src/components/RoomReservationForm.tsx");
  assert.match(form, /Reservasi tetap bisa dikirim/);
  assert.match(form, /type="submit" disabled=\{sending\}/);
});

test("without the database addition the room page keeps working and hides reservations", () => {
  const repo = read("src/infrastructure/repositories/roomEventReservationsRepository.ts");
  const page = read("src/components/JadwalRuangan.tsx");
  assert.match(repo, /if \(error && notInstalled\(error\)\) return null;/);
  assert.match(page, /roomRequests === null \|\| !eventsLoaded \|\| eventLoadError \? "HIDDEN"/);
});

test("anonymous callers may only ask and read; only Admin or Wakasek decides, and every step is recorded", () => {
  const sql = read("supabase/migrations/202612270001_v4_1_room_reservation_requests.sql");
  const grants = [...sql.matchAll(/GRANT EXECUTE ON FUNCTION public\.(\w+)[^;]*TO ([^;]+);/g)].map(match => `${match[1]}:${match[2]}`);
  assert.deepEqual(grants, [
    "ejadwal_request_room_v1:anon,authenticated", "ejadwal_room_requests_v1:anon,authenticated",
    "ejadwal_room_requests_waiting_v1:authenticated", "ejadwal_decide_room_request_v1:authenticated",
  ]);
  for (const helper of ["ejadwal_jp_hours_v1", "ejadwal_room_request_holds_v1", "ejadwal_room_jp_user_v1"])
    assert.match(sql, new RegExp(`REVOKE ALL ON FUNCTION public\\.${helper}\\([^;]*FROM PUBLIC,anon,authenticated;`));
  assert.equal(sql.match(/RAISE EXCEPTION 'ADMIN_OR_WAKASEK_REQUIRED'/g)?.length, 2);
  assert.match(sql, /'ROOM_REQUEST_SUBMITTED'/);
  assert.match(sql, /'ROOM_REQUEST_'\|\|p_action/);
  assert.doesNotMatch(sql, /\b(DELETE FROM|DROP TABLE|TRUNCATE)\b/i);
});
