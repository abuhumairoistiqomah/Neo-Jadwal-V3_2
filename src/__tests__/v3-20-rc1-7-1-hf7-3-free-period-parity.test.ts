import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {buildTeacherLeaveSlots} from '../domain/leaveRequest';
import type {ScheduleItem, JadwalInsidentalItem} from '../domain/models';

const date = '2026-11-11'; // Wednesday
const master = (id: string, period: number, teacher1: string, teacher2 = ''): ScheduleItem => ({
  id, hari:'Rabu',kelas:'02 INTER 2 I',jam_ke:period,mapel:'Math',
  mulai:'10:00',selesai:'11:00',guru1:teacher1,guru2:teacher2,
  guru3:'',guru4:'',guru5:'',guru6:'',kelasgabung:'Tidak',
});
const incidental = (replaceTeachers: boolean): JadwalInsidentalItem => ({
  id:'dated',tanggal:date,kelas:'02 INTER 2 I',jam_ke:3,mapel:'',
  guru1:replaceTeachers?'GURU PENGGANTI':'',guru2:'',guru3:'',guru4:'',guru5:'',guru6:'',
  replaceTeachers,kelasgabung:'',ruangan:'',
});
const slots = (replaceTeachers: boolean) => buildTeacherLeaveSlots({
  teacherName:'YUSRIL IZA MAHENDRA',scheduleDate:date,
  schedules:[master('jp3',3,'GURU LAIN','YUSRIL IZA MAHENDRA'),master('jp4',4,'YUSRIL IZA MAHENDRA')],
  jadwalInsidental:[incidental(replaceTeachers)],
});

test('effective JP FREE after dated full-team replacement, JP4 teaching is unchanged',()=>{
  const rows=slots(true);
  assert.equal(rows.find(x=>x.period===3)?.periodType,'FREE');
  assert.equal(rows.find(x=>x.period===4)?.periodType,'TEACHING');
});

test('room/subject-only incidental with no teacher-team replacement still inherits master teacher',()=>{
  assert.equal(slots(false).find(x=>x.period===3)?.periodType,'TEACHING');
});

test('HF7.3 SQL validates explicit team replacement without master fall-through',()=>{
  const sql=readFileSync('supabase/migrations/202611110003_v3_20_rc1_7_1_hf7_3_free_period_team_override_parity.sql','utf8');
  assert.match(sql,/create or replace function public\.ejadwal_teacher_scheduled_for_leave_slot/);
  assert.match(sql,/if v_has_teacher_override then[\s\S]*ito\.action = 'SET'[\s\S]*return coalesce\(v_found, false\)/);
  assert.match(sql,/if v_master_id is null then return false/);
  assert.match(sql,/p_period = 0 and exists/);
  assert.match(sql,/regexp_split_to_table/);
  assert.doesNotMatch(sql,/when ito\.position is not null then[\s\S]*else[\s\S]*smt\.teacher_id/);
});
