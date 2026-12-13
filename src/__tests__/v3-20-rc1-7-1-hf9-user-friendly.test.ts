import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { en, ar, tr } from '../i18n/translations';

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');
const app = read('App.tsx');
const dashboard = read('components/Dashboard.tsx');
const leaveForm = read('components/LeaveRequestForm.tsx');

test('HF9: guests do not see locked admin menus on desktop or mobile', () => {
  assert.equal((app.match(/if \(!showItem\) return null;/g) ?? []).length, 2);
  assert.doesNotMatch(app, />Lock</);
  assert.doesNotMatch(app, /opacity-50 border-dashed/);
  assert.doesNotMatch(dashboard, /Akses Fitur Khusus Admin Terkunci/);
});

test('HF9: staff login stays reachable from the sidebar switch; duplicate footer route is removed', () => {
  assert.match(app, /id="sidebar-admin-toggle"/);
  assert.match(app, /id="sidebar-admin-toggle-compact"/);
  assert.match(app, /id="mobile-admin-toggle"/);
  assert.match(app, /t\("Login Staf"\)/);
  assert.doesNotMatch(app, /footer-btn-admin-route/);
  assert.doesNotMatch(app, /Rute Login \(\/admin\)/);
  // Direct admin URLs (/admin, ?admin=true) still open the login modal.
  assert.match(app, /window\.location\.search\.includes\("admin=true"\)/);
});

test('HF9: no developer version labels or Supabase jargon on user screens', () => {
  for (const [path, banned] of [
    ['components/LeaveRequestForm.tsx', /V3\.12\.5 Teacher-Owned/],
    ['components/LateTaskCompletion.tsx', /V3\.12\.5 Task Recovery/],
    ['components/LeaveApprovalAdmin.tsx', /V3\.13\.3 •/],
    ['components/OperationalCalendarV319Admin.tsx', /Batas RC4/],
    ['components/InputGuruPengganti.tsx', /Shadow preview V3\.10/],
    ['App.tsx', /Refresh Supabase/],
  ] as const) assert.doesNotMatch(read(path), banned, path);
});

test('HF9: leave form shows friendly status and a searchable teacher picker', () => {
  assert.match(leaveForm, /leaveStatusLabel\(success\.status\)/);
  assert.match(leaveForm, /<SearchableSelect/);
  assert.doesNotMatch(leaveForm, /Pilihan JP dan materi tugas dikosongkan/);
});

test('HF9: new labels exist in English and Arabic', () => {
  for (const key of ['Login Staf', 'Mode Staf Aktif', 'Khusus Admin & Wakakur', 'Muat Ulang Data',
    'Input Badal', 'Daftar Badal dari Izin', 'Perizinan Guru', 'Lengkapi Tugas Badal', 'Cari nama guru...']) {
    assert.ok(en[key] && ar[key], `missing translation: ${key}`);
    assert.notEqual(tr(key, 'en'), key);
  }
});
