import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {emptyPermissionPatternStatistics,formatPermissionEventCounts,parsePermissionPatternStatistics} from '../domain/permissionPatternStatistics.ts';
import {buildTeacherAnalyticsCsv,sortTeacherActivityRows,selectManagementCategoryTeacherRows,type ManagementTeacherAnalyticsRow} from '../domain/managementAnalytics.ts';
const raw={teacher_id:'t1',late_total:5,late_personal:3,late_duty:1,late_other:1,early_total:2,early_personal:0,early_duty:2,early_other:0,review_days:1};
const read=(file:string)=>readFileSync(file,'utf8');
const row=(teacherId:string,late:number|null):ManagementTeacherAnalyticsRow=>({teacherId,teacherName:teacherId,gender:'',regularWeeklyJp:0,leaveDays:0,absencePeriods:0,teachingAbsencePeriods:0,freeAbsencePeriods:0,homeroomAbsencePeriods:0,substitutePeriods:0,taskEligiblePeriods:0,taskReadyPeriods:0,taskReadinessPct:0,effectiveTeachingJp:0,lateArrivalCount:late});
test('format total with mutually exclusive personal, duty and other; missing is not zero',()=>{
 const r=parsePermissionPatternStatistics({rows:[raw]}).t1;
 assert.equal(formatPermissionEventCounts(r.late),'5 (3/1) · Lain: 1');
 assert.equal(formatPermissionEventCounts(r.early),'2 (0/2)');
 assert.equal(formatPermissionEventCounts(emptyPermissionPatternStatistics().late),'0 (0/0)');
 assert.equal(formatPermissionEventCounts(null),'—');
 assert.equal(r.reviewDays,1);
});
test('reject malformed, mismatched or duplicate aggregates',()=>{
 for(const value of [null,[],{rows:[{...raw,late_total:4}]},{rows:[{...raw,early_duty:-1}]},{rows:[{...raw,late_duty:null}]},{rows:[raw,raw]}]) assert.throws(()=>parsePermissionPatternStatistics(value));
 assert.deepEqual(Object.keys(parsePermissionPatternStatistics({rows:[]})),[]);
});
test('sort by event totals, unavailable last, and CSV preserves breakdown/review',()=>{
 const a={...row('a',5),nonSchoolDutyLeaveDays:3,permissionPatterns:parsePermissionPatternStatistics({rows:[raw]}).t1};
 const b=row('b',1),c=row('c',null);
 assert.deepEqual(sortTeacherActivityRows([b,c,a],'lateArrivalCount','desc').map(r=>r.teacherId),['a','b','c']);
 assert.deepEqual(sortTeacherActivityRows([b,c,a],'lateArrivalCount','asc').map(r=>r.teacherId),['b','a','c']);
 const csv=buildTeacherAnalyticsCsv([a,c]);
 assert.match(csv,/"5 \(3\/1\) · Lain: 1","2 \(0\/2\)","1"/);
 assert.match(csv,/"—","—","—"$/);
 const [header,aLine,cLine]=csv.split('\n').map(line=>line.split(','));
 assert.deepEqual(header,[
  '"Guru"','"Total JP Mengajar Efektif"','"Total JP Izin"','"Total Hari Mengajar Efektif"','"Total Hari Izin"',
  '"Persentase JP Mengajar"','"Persentase JP Mengajar (Non Tugas Sekolah)"','"Total Hari Terdampak (Non Tugas Sekolah)"',
  '"Persentase JP Izin"','"Izin Datang Terlambat — Total (Pribadi/Tugas)"','"Izin Pulang Cepat — Total (Pribadi/Tugas)"','"Hari Pola Izin Perlu Review"',
 ]);
 assert.equal(aLine.length,header.length);
 assert.equal(cLine.length,header.length);
 assert.equal(aLine[7],'"3"');
 assert.equal(cLine[7],'"—"');
});
test('category selection preserves all-category event counts independently of selected JP filter',()=>{
 const a={...row('a',5),permissionPatterns:parsePermissionPatternStatistics({rows:[raw]}).t1};
 const filtered=selectManagementCategoryTeacherRows([a],[{teacherId:'a',category:'PERSONAL',teachingJp:1,otherJp:0,days:1}],'PERSONAL');
 assert.equal(filtered[0].permissionPatterns?.late.total,5);
});
test('staff aggregate reuses backend-only RPC, splits 181-day range and counts segments separately',()=>{
 const sql=read('supabase/migrations/202612030003_v3_20_hf10_3_permission_statistics.sql');
 assert.match(sql,/auth\.uid\(\) IS NULL OR public\.current_user_is_staff\(\) IS NOT TRUE/);
 assert.match(sql,/GRANT EXECUTE .* TO authenticated;/);
 assert.match(sql,/ejadwal_teacher_daily_permission_patterns_v1\(/);
 assert.match(sql,/chunk\.n \* 31 \+ 30/);
 assert.match(sql,/p_date_end - p_date_start > 180/);
 assert.match(sql,/classification_status = 'OK' AND e\.active IS TRUE/);
 assert.match(sql,/\('LATE', p\.is_late_arrival, p\.late_arrival_periods\)/);
 assert.match(sql,/\('EARLY', p\.is_early_departure, p\.early_departure_periods\)/);
 assert.match(sql,/ELSE 'OTHER'/);
 assert.match(sql,/IS DISTINCT FROM '\["PERSONAL"\]'::jsonb/);
 const rawSql=read('supabase/migrations/202612030002_v3_20_hf10_3_permission_patterns.sql');
 assert.match(rawSql,/GRANT EXECUTE .* TO service_role;/);
});
test('both menus use the same staff summary and expose failed loads instead of zero',()=>{
 const repo=read('src/infrastructure/repositories/permissionPatternStatisticsRepository.ts');
 assert.match(repo,/rows:null,error:/);
 for(const name of ['managementAnalyticsRepository','teacherIndividualStatisticsRepository']) assert.match(read(`src/infrastructure/repositories/${name}.ts`),/loadPermissionPatternStatistics\(/);
 for(const name of ['ManagementAnalytics','TeacherIndividualStatistics']) {const ui=read(`src/components/${name}.tsx`);assert.match(ui,/formatPermissionEventCounts\(/);assert.match(ui,/permissionPatternError/);}
});
