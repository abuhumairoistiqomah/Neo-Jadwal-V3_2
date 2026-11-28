import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import type { ScheduleItem } from "../domain/models";
import { resolveDashboardClassTime } from "../domain/schedule/dashboardClassTime";

const master = (kelas: string, hari: string, period: number, mulai: string, selesai: string): ScheduleItem => ({
  id: `${kelas}-${hari}-${period}`, kelas, hari, jam_ke: period, mulai, selesai,
  mapel: "Math", guru1: "A", guru2: "", guru3: "", guru4: "", guru5: "", guru6: "", kelasgabung: "Tidak",
});
const pick = (kelas: string, hari: string, period: number, schedules: ScheduleItem[], effectiveItems: Array<ScheduleItem & {source?: string}> = []) =>
  resolveDashboardClassTime({className: kelas, day: hari, period, schedules, effectiveItems});

test("HF7.5: JP2 Mon–Thu ikhwan does not borrow 09:00 akhwat even when akhwat appears first", () => {
  for (const day of ["Senin", "Selasa", "Rabu", "Kamis"]) {
    const list = [master("01 INTER 1 A", day, 2, "09:00", "10:00"), master("01 INTER 1 I", day, 2, "08:40", "09:40")];
    assert.equal(pick("01 INTER 1 I", day, 2, list), "08:40 - 09:40");
    assert.equal(pick("01 INTER 1 A", day, 2, list), "09:00 - 10:00");
  }
});

test("HF7.5: Friday JP3 preserves 10:20 for grades 1–2, 10:30 for grade 3+", () => {
  const list = [master("01 INTER 1 I", "Jumat", 3, "09:30", "10:20"), master("03 INTER 1 I", "Jumat", 3, "09:30", "10:30"), master("12 AE 1 A", "Jumat", 3, "09:30", "10:30")];
  assert.equal(pick("01 INTER 1 I", "Jumat", 3, list), "09:30 - 10:20");
  assert.equal(pick("03 INTER 1 I", "Jumat", 3, list), "09:30 - 10:30");
  assert.equal(pick("12 AE 1 A", "Jumat", 3, list), "09:30 - 10:30");
});

test("HF7.5: dated incidental time wins for selected class, never from another class", () => {
  const list = [master("01 INTER 1 I", "Senin", 2, "08:40", "09:40")];
  const other = {...master("01 INTER 1 A", "Senin", 2, "09:20", "10:20"), source: "INCIDENTAL_OVERRIDE"};
  const own = {...master("01 INTER 1 I", "Senin", 2, "08:50", "09:50"), source: "INCIDENTAL_OVERRIDE"};
  assert.equal(pick("01 INTER 1 I", "Senin", 2, list, [other, own]), "08:50 - 09:50");
  assert.equal(pick("01 INTER 1 I", "Senin", 2, list, [other]), "08:40 - 09:40");
});

test("HF7.5: proper effective class slot wins, even when master list is stale", () => {
  const list = [master("05 INTER 1 I", "Jumat", 3, "09:30", "10:20")];
  const effective = [{...master("05 INTER 1 I", "Jumat", 3, "09:30", "10:30"), source: "MASTER"}];
  assert.equal(pick("05 INTER 1 I", "Jumat", 3, list, effective), "09:30 - 10:30");
});

test("HF7.5: Monday–Thursday JP6 grade 1/2 special end kept, dated override respected", () => {
  assert.equal(pick("02 INTER 1 I", "Kamis", 6, [master("02 INTER 1 I", "Kamis", 6, "14:00", "15:00")]), "14:00 - 14:20");
  assert.equal(pick("03 INTER 1 I", "Kamis", 6, [master("03 INTER 1 I", "Kamis", 6, "14:00", "15:00")]), "14:00 - 15:00");
  const dated = [{...master("02 INTER 1 I", "Kamis", 6, "13:40", "14:00"), source: "INCIDENTAL_OVERRIDE"}];
  assert.equal(pick("02 INTER 1 I", "Kamis", 6, [], dated), "13:40 - 14:00");
});

test("HF7.5: selecting a class never uses similarly named or other grade clocks", () => {
  const list = [master("01 INTER 3 I", "Senin", 2, "09:00", "10:00"), master("01 INTER 3 A", "Senin", 2, "08:40", "09:40")];
  assert.equal(pick("01 INTER 3 I", "Senin", 2, list), "09:00 - 10:00");
  assert.equal(pick("01 INTER 3 A", "Senin", 2, list), "08:40 - 09:40");
});

test("HF7.5: an empty slot without its own stored clock does not display another class time", () => {
  assert.equal(pick("02 INTER 1 I", "Jumat", 3, [master("03 INTER 1 I", "Jumat", 3, "09:30", "10:30")]), "—");
});

test("HF7.5: Dashboard must call class-scoped resolver, never grade-band schedule.find", () => {
  const ui = readFileSync("src/components/Dashboard.tsx", "utf8");
  assert.match(ui, /resolveDashboardClassTime\(\{[\s\S]*?className: selectedClass,[\s\S]*?effectiveItems: period\.items,[\s\S]*?schedules,/);
  assert.doesNotMatch(ui, /const matchingScheduleForTime = schedules\.find/);
});
