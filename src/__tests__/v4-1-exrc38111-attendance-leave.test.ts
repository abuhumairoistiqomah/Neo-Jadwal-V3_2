import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {buildPublicLeaveSubmission,buildTeacherLeaveSlots} from '../domain/leaveRequest';
import {validAttendanceLeave,attendanceLeaveLabel} from '../domain/attendanceLeave';
import {buildManagementLeavePermissionMessage} from '../domain/whatsappTemplates';
import {buildIndividualTeacherStatistics} from '../domain/teacherIndividualStatistics';
import {summarizeAbsenceCategories} from '../domain/leaveClassificationV320';
import type {KalenderAkademikItem} from '../domain/models';
const date='2026-12-18';
const holiday:KalenderAkademikItem={id:'test',tanggal_mulai:date,tanggal_selesai:date,nama_kegiatan:'Libur siswa',tipe:'Libur',cakupan:'Semua',status:'Aktif'};
const basic={teacherName:'Guru Uji',scheduleDate:date,requestType:'FULL_DAY' as const,reason:'Keperluan',detail:'Penugasan administrasi',slots:[]};
const sql=readFileSync('supabase/migrations/202612220001_v4_1_exrc38111_attendance_leave.sql','utf8');
test('reported Friday holiday scenario yields no JP but explicit attendance leave builds payload',()=>{
 assert.deepEqual(buildTeacherLeaveSlots({teacherName:basic.teacherName,scheduleDate:date,schedules:[],kalenderAkademik:[holiday]}),[]);
 const p=buildPublicLeaveSubmission({...basic,attendanceOnly:{startTime:null,endTime:null}});
 assert.deepEqual([p.p_slots,p.p_periods,p.p_tasks],[[],[],[]]);
 assert.equal(p.p_attendance_start,null);assert.equal(p.p_attendance_end,null);
});
test('ordinary empty selection cannot be mistaken for a valid partial leave',()=>{
 assert.throws(()=>buildPublicLeaveSubmission({...basic,requestType:'PARTIAL'}),/minimal satu JP/);
 assert.throws(()=>buildPublicLeaveSubmission({...basic,requestType:'PARTIAL',attendanceOnly:{startTime:null,endTime:null}}));
});
test('partial attendance range is same-day minute precision, not a fabricated JP',()=>{
 const attendanceOnly={startTime:'08:00',endTime:'10:30'};
 const p=buildPublicLeaveSubmission({...basic,requestType:'PARTIAL',attendanceOnly});
 assert.deepEqual(p.p_periods,[]);assert.equal(p.p_attendance_end,'10:30');
 for(const [startTime,endTime] of [['10:00','08:00'],['10:00','10:00'],['25:00','26:00'],['8:00','10:00'],['08:00','24:00']])assert.equal(validAttendanceLeave('PARTIAL',{startTime,endTime}),false);
 assert.equal(validAttendanceLeave('FULL_DAY',attendanceOnly),false);
 assert.throws(()=>buildPublicLeaveSubmission({...basic,attendanceOnly,requestType:'PARTIAL',tasks:[{period:1}]}));
});
test('regular full day preserves JP payload and omits attendance RPC parameters',()=>{
 const slots=buildTeacherLeaveSlots({teacherName:basic.teacherName,scheduleDate:date,schedules:[]});
 const p=buildPublicLeaveSubmission({...basic,slots});
 assert.ok(p.p_periods.length>0);assert.equal('p_attendance_start' in p,false);
 assert.throws(()=>buildPublicLeaveSubmission({...basic,slots,attendanceOnly:{startTime:null,endTime:null}}));
});
test('WhatsApp and approval label describe actual time',()=>{
 assert.match(buildManagementLeavePermissionMessage({...basic,requestType:'PARTIAL',attendanceOnly:{startTime:'08:00',endTime:'10:30'}}),/08:00–10:30 WIB.*tanpa JP/);
 assert.match(buildManagementLeavePermissionMessage({...basic,attendanceOnly:{startTime:null,endTime:null}}),/1 hari penuh.*tanpa JP/);
 assert.equal(attendanceLeaveLabel('PARTIAL','08:00:00','10:30:00'),'08:00–10:30 WIB • tanpa JP');
});
test('approved no-JP day is one category day and zero JP, including holidays',()=>{
 const day={date,reason:'Sakit',requestType:'FULL_DAY' as const,absenceCategory:'PERSONAL' as const};
 const s=buildIndividualTeacherStatistics({teacherName:'Guru Uji',schedules:[],academicEvents:[holiday],profile:{teacherId:'1',teacherName:'Guru Uji',dateStart:date,dateEnd:date,units:[],attendanceDays:[day,day]}});
 assert.equal(s.totalLeaveJp,0);assert.equal(s.homeroomLeaveJp,0);assert.equal(s.freeLeaveJp,0);
 assert.equal(s.absentDatesByScope.FULL_DAY,1);assert.equal(s.categoryBreakdown.PERSONAL.days,1);
 assert.equal(s.categoryBreakdown.PERSONAL.totalJp,0);assert.equal(s.leaveReasonRecords[0].totalJp,0);assert.equal(s.chronological[0].attendanceOnly?.date,date);
});
test('day and existing JP on same date do not duplicate category days or inflate JP',()=>{
 const result=summarizeAbsenceCategories([{date,period:1,periodType:'TEACHING',category:'PERSONAL'},{date,period:null,periodType:'ATTENDANCE_DAY',category:'PERSONAL'}]);
 assert.deepEqual(result.PERSONAL,{days:1,teachingJp:1,otherJp:0,totalJp:1});
});
test('security checks, atomic orig health creation and shared role-checked approval',()=>{
 const body=sql.split('CREATE FUNCTION public.ejadwal_submit_attendance_leave_v1')[1].split('END $$;')[0];
 for(const pattern of [/ejadwal_health_validate_submission/,/ejadwal_health_staff_guard/,/STAFF_REQUIRED/,/pg_advisory_xact_lock/,/DUPLICATE_ACTIVE_LEAVE_REQUEST/,/ATTENDANCE_LEAVE_HAS_ACTIVE_JP/,/ejadwal_health_create\(rid,NULL/,/ejadwal_decide_leave_request\(rid,'APPROVE'/,/p_slots IS DISTINCT FROM '\[\]'::jsonb/])assert.match(body,pattern);
 assert.doesNotMatch(body,/INSERT INTO public\.(leave_request_periods|leave_request_slots|coverage_slots|leave_request_tasks)/i);
 assert.match(sql,/attendance_leave_approval_guard/);
 assert.match(sql,/attendance_leave_period_guard/);
});
test('day analytics use null period or independent date records, public projection omits health details',()=>{
 assert.equal((sql.match(/NULL::integer,'ATTENDANCE_DAY'/g)||[]).length,2);
 assert.match(sql,/COUNT\(period\)::int AS jp_total/);
 assert.match(sql,/attendance_days/);
 const projection=sql.split('CREATE OR REPLACE FUNCTION public.ejadwal_daily_leave_v1')[1].split('$$;')[0];
 assert.match(projection,/r.status='APPROVED'/);assert.match(projection,/attendance_start/);assert.doesNotMatch(projection,/h\.answers|h\.notes/);
});
