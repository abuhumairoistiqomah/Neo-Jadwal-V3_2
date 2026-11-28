import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { groupPendingTasksByDay, nextPendingTaskOnSameDay, findStoredTaskAccess, saveStoredTaskAccess } from '../domain/taskRecovery.ts';

const sessions = [
  { key: 'fri-jp2', tanggal: '2026-11-13', jam_ke: 2 },
  { key: 'fri-jp1', tanggal: '2026-11-13', jam_ke: 1 },
  { key: 'mon-jp1', tanggal: '2026-11-16', jam_ke: 1 },
];

test('HF7.4: pending JP are grouped and ordered by calendar day', () => {
  const days = groupPendingTasksByDay(sessions);
  assert.deepEqual(days.map((day) => [day.date, day.sessions.map((s) => s.jam_ke)]), [
    ['2026-11-13', [1, 2]],
    ['2026-11-16', [1]],
  ]);
});

test('HF7.4: finishing JP1 continues to JP2, never jumps to the next date', () => {
  const days = groupPendingTasksByDay(sessions);
  assert.deepEqual(nextPendingTaskOnSameDay(days[0].sessions, days[0].sessions[0]), days[0].sessions[1]);
  assert.equal(nextPendingTaskOnSameDay([days[0].sessions[1], days[1].sessions[0]], days[0].sessions[1]), null);
});

test('HF7.4: stored access reused across JP of same teacher/date, not another teacher/date', () => {
  const store = new Map<string, string>();
  const previous = Object.getOwnPropertyDescriptor(globalThis, 'localStorage');
  Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: {
    getItem: (key: string) => store.get(key) || null,
    setItem: (key: string, value: string) => { store.set(key, value); },
  } });
  try {
    saveStoredTaskAccess({ requestCode:'REQ-A', teacherName:'LULU LATIFA', scheduleDate:'2026-11-13', uploadToken:'TOKEN-1', expiresAt:'2099-11-13T12:00:00Z' });
    assert.equal(findStoredTaskAccess('LULU LATIFA','2026-11-13')?.uploadToken, 'TOKEN-1');
    assert.equal(findStoredTaskAccess('LULU LATIFA','2026-11-16'), null);
    assert.equal(findStoredTaskAccess('GURU LAIN','2026-11-13'), null);
    saveStoredTaskAccess({ requestCode:'REQ-B', teacherName:'LULU LATIFA', scheduleDate:'2026-11-16', uploadToken:'TOKEN-2', expiresAt:'2000-01-01T00:00:00Z' });
    assert.equal(findStoredTaskAccess('LULU LATIFA','2026-11-16'), null);
  } finally {
    if (previous) Object.defineProperty(globalThis, 'localStorage', previous);
    else Reflect.deleteProperty(globalThis, 'localStorage');
  }
});

test('HF7.4: page keeps access after saving JP, admin password remains per request', () => {
  const ui = readFileSync('src/components/LateTaskCompletion.tsx','utf8');
  const admin = readFileSync('src/components/ApprovedLeaveMaintenanceAdmin.tsx','utf8');
  const sql = readFileSync('supabase/migrations/202611110004_v3_20_rc1_7_1_hf7_4_daily_task_access.sql','utf8');
  assert.match(ui, /groupPendingTasksByDay<MissingTaskSession>\(visibleSessions\)/);
  assert.match(ui, /nextPendingTaskOnSameDay\(visibleSessions, active\)/);
  assert.match(ui, /setActiveKey\(nextSession\?\.key \|\| ""\)/);
  assert.match(ui, /Satu kali masukkan Password Tugas/);
  assert.match(admin, /Satu password untuk semua JP dalam pengajuan izin/);
  assert.match(sql, /interval '24 hours'/);
  assert.match(sql, /role in \('ADMIN','WAKASEK'\)/);
  assert.match(sql, /TASK_PASSWORD_TEMPORARILY_LOCKED/);
  assert.doesNotMatch(sql, /create table/i);
});


test('HF7.5.1: daily grouping retains the substitute, class and subject on each JP', () => {
  type FullSession = { key: string; tanggal: string; jam_ke: number; kelas: string; mapel: string; guru_pengganti: string };
  const richSessions: FullSession[] = [
    { key: 'day-jp2', tanggal: '2026-11-13', jam_ke: 2, kelas: '06 INTER 1 I', mapel: 'Arabic', guru_pengganti: 'GURU B' },
    { key: 'day-jp1', tanggal: '2026-11-13', jam_ke: 1, kelas: '10 AE 2 A', mapel: 'Arabic', guru_pengganti: 'GURU A' },
  ];
  const days = groupPendingTasksByDay<FullSession>(richSessions);
  // Compile-time regression: grouped entries retain FullSession, not only DatedPendingTask.
  const session: FullSession = days[0].sessions[0];
  assert.equal(session.guru_pengganti, 'GURU A');
  assert.equal(session.kelas, '10 AE 2 A');
  assert.equal(session.mapel, 'Arabic');
  assert.equal(days[0].sessions[1].guru_pengganti, 'GURU B');
});
