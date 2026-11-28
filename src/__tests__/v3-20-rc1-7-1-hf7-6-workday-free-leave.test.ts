import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {buildTeacherLeaveSlots,buildPublicLeaveSubmission} from '../domain/leaveRequest';
import {buildManagementLeavePermissionMessage} from '../domain/whatsappTemplates';
import type {KalenderAkademikItem, ScheduleItem, Teacher} from '../domain/models';

const monday='2026-11-16';
const teacher:Teacher={nama:'GURU A',mapel_utama:'',rumpun:'',jenjang:'',tugas_tambahan:'',keterangan:''};
const lesson:ScheduleItem={
  id:'s1',kelas:'01 INTER 1 I',hari:'Senin',jam_ke:2,mulai:'08:40',selesai:'09:40',
  mapel:'Math',guru1:'GURU A',guru2:'',guru3:'',guru4:'',guru5:'',guru6:'',kelasgabung:'Tidak',
};
const event=(type:string):KalenderAkademikItem=>({
  id:'event',tanggal_mulai:monday,tanggal_selesai:monday,
  nama_kegiatan:type==='Libur'?'Libur sekolah':'Rumah Tahfidz 3',
  tipe:type,cakupan:'Semua',status:'Aktif',
});

test('HF7.6 weekday with zero active lessons still offers FREE attendance slots',()=>{
  const slots=buildTeacherLeaveSlots({teacherName:'GURU A',teacher,scheduleDate:monday,schedules:[]});
  assert.deepEqual(slots.map(s=>s.period),[0,1,2,3,4,5,6]);
  assert.ok(slots.every(s=>s.periodType==='FREE' && s.assignments.length===0));
  const payload=buildPublicLeaveSubmission({teacherName:'GURU A',scheduleDate:monday,requestType:'FULL_DAY',reason:'Kegiatan keluarga',slots});
  assert.equal(payload.p_slots.length,0);
  assert.equal(payload.p_tasks.length,0);
  assert.equal(payload.p_periods.length,7);
});

test('HF7.6 Friday fallback uses JP0–JP5; weekend remains unavailable',()=>{
  const friday=buildTeacherLeaveSlots({teacherName:'GURU A',teacher,scheduleDate:'2026-11-20',schedules:[]});
  assert.deepEqual(friday.map(s=>s.period),[0,1,2,3,4,5]);
  const saturday=buildTeacherLeaveSlots({teacherName:'GURU A',teacher,scheduleDate:'2026-11-21',schedules:[]});
  assert.equal(saturday.length,0);
});

test('HF7.6 all-school non-KBM activity allows FREE-only full-day leave',()=>{
  const slots=buildTeacherLeaveSlots({teacherName:'GURU A',teacher,scheduleDate:monday,schedules:[lesson],kalenderAkademik:[event('Kegiatan')]});
  assert.deepEqual(slots.map(s=>s.period),[0,1,2,3,4,5,6]);
  assert.ok(slots.every(s=>s.periodType==='FREE'));
});

test('HF7.6 school holiday is not automatically treated as a working day',()=>{
  const slots=buildTeacherLeaveSlots({teacherName:'GURU A',teacher,scheduleDate:monday,schedules:[lesson],kalenderAkademik:[event('Libur')]});
  assert.deepEqual(slots,[]);
});

test('HF7.6 homeroom JP0 needs coverage only when that class activity is active',()=>{
  const wali={...teacher,wali_kelas:'01 INTER 1 I'};
  const active=buildTeacherLeaveSlots({teacherName:'GURU A',teacher:wali,scheduleDate:monday,schedules:[lesson]});
  assert.equal(active.find(s=>s.period===0)?.periodType,'TEACHING');
  assert.equal(active.find(s=>s.period===2)?.periodType,'TEACHING');
  const cancelled=buildTeacherLeaveSlots({teacherName:'GURU A',teacher:wali,scheduleDate:monday,schedules:[lesson],kalenderAkademik:[event('Kegiatan')]});
  assert.equal(cancelled.find(s=>s.period===0)?.periodType,'FREE');
  assert.ok(cancelled.every(s=>s.periodType==='FREE'));
});

test('HF7.6 WA template requests exact reason and duration, prefilled where available',()=>{
  const message=buildManagementLeavePermissionMessage({
    reason:'Sakit',detail:'Pemeriksaan dokter',requestType:'PARTIAL',scheduleDate:monday,selectedPeriods:[2,3,2],
  });
  assert.match(message,/Assalamu'alaikum, saya ingin meminta persetujuan izin kepada manajemen\./);
  assert.match(message,/Rincian alasan: Sakit — Pemeriksaan dokter/);
  assert.match(message,/Rincian berapa lama akan izin: 2 JP \(JP 2, 3\) pada 2026-11-16/);
  const blank=buildManagementLeavePermissionMessage({});
  assert.match(blank,/\[Jelaskan alasan izin/);
  assert.match(blank,/\[Isi tanggal, jam mulai/);
});

test('HF7.6 database entrypoints normalize invalid TEACHING and preserve approval protection',()=>{
  const sql=readFileSync('supabase/migrations/202611170001_v3_20_rc1_7_1_hf7_6_workday_free_leave.sql','utf8');
  const form=readFileSync('src/components/LeaveRequestForm.tsx','utf8');
  assert.match(sql,/CREATE OR REPLACE FUNCTION public\.ejadwal_school_period_active/i);
  assert.match(sql,/NOT EXISTS \([\s\S]*?public\.academic_events/);
  assert.match(sql,/CREATE OR REPLACE FUNCTION public\.ejadwal_normalize_leave_workday_v320/i);
  assert.match(sql,/NOT public\.ejadwal_teacher_has_active_teaching_at_period/);
  assert.match(sql,/converted_free_periods/);
  assert.match(sql,/ejadwal_submit_public_leave_request_v4/);
  assert.match(sql,/ejadwal_submit_staff_leave_v1/);
  assert.match(sql,/current_user_is_staff/);
  assert.match(form,/buildManagementLeavePermissionMessage/);
  assert.match(form,/convertedFreePeriods/);
});
