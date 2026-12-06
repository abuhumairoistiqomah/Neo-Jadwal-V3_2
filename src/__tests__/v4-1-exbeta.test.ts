import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {formatExamDate} from '../domain/examDateDisplay';
import {defaultExamDate,currentExamSession} from '../domain/examSchedule';
import {canSeeWorkspaceItem} from '../domain/examCommitteeAccess';
const read=(name:string)=>readFileSync(`src/components/${name}.tsx`,'utf8');
test('Indonesian weekday and padded calendar date for all seven days',()=>{
 const days=['Minggu','Senin','Selasa','Rabu','Kamis','Jumat','Sabtu'];
 days.forEach((d,i)=>assert.equal(formatExamDate(`2026-12-${String(i+6).padStart(2,'0')}`),`${d}, ${String(i+6).padStart(2,'0')}/12/2026`));
});
test('calendar date is timezone independent and works across leap days and year boundaries',()=>{
 assert.equal(formatExamDate('2024-02-29'),'Kamis, 29/02/2024');
 assert.equal(formatExamDate('2027-01-01'),'Jumat, 01/01/2027');
 assert.equal(formatExamDate('2026-12-07','en'),'Monday, 07/12/2026');
 assert.equal(formatExamDate('2026-12-07','ar'),'الاثنين, 07/12/2026');
});
test('empty and invalid calendar values are not coerced into valid-looking dates',()=>{
 for(const d of ['','2026-02-30','bad','2026-13-01'])assert.equal(formatExamDate(d),d);
});
test('public schedule labels use localized dates but ISO keys remain intact',()=>{
 const s=read('ExamScheduleWorkspace');
 assert.match(s,/value=\{d\}>\{formatExamDate\(d,language\)\}/);
 assert.match(s,/dateOptions.map\(d=>/);assert.match(s,/\.\.\.\(date\?\[date\]:\[\]\)/);
 assert.match(s,/formatExamDate\(x.date,language\)/);assert.match(s,/formatExamDate\(r.exam_date,language\)/);
 assert.match(s,/date:selectedDate/);
});
test('import date options retain explicit ISO values and preview labels are localized',()=>{
 const s=read('ExamMatrixImporter');assert.match(s,/key=\{x\} value=\{x\}>\{formatExamDate\(x,language\)\}/);
 assert.match(s,/formatExamDate\(x.date,language\)/);assert.match(s,/targetDates.map\(d=>formatExamDate\(d,language\)\)/);
});
test('native date inputs retain ISO values while showing weekday helper',()=>{
 for(const name of ['ExamAnalyticsWorkspace','ExamBadalWorkspace','ExamControllingWorkspace','ExamLogWorkspace','ExamLeaveEditor','ExamScheduleEditor']){
  const s=read(name);assert.match(s,/type="date"[^\n]*?value=\{date\}/);assert.match(s,/date&&<span[^>]*>\{formatExamDate\(date,language\)\}/);
 }
});
test('beta gate: default exam date and active session remain based on ISO not labels',()=>{
 assert.equal(defaultExamDate(['2026-12-04','2026-12-07'],'2026-12-06'),'2026-12-07');
 const ss=[{exam_date:'2026-12-07',session_code:'S1',start_time:'08:00',end_time:'10:00'}];
 assert.equal(currentExamSession(ss,'2026-12-07','2026-12-07','08:00'),'S1');
 assert.equal(currentExamSession(ss,'2026-12-07','2026-12-07','10:00'),null);
 assert.equal(currentExamSession(ss,'2026-12-07','2026-12-06','09:00'),null);
});
test('beta gate: committee retains teacher routes and only three privileged read routes',()=>{
 assert.equal(canSeeWorkspaceItem({id:'exam-room',adminOnly:false},false,true),true);
 for(const id of ['exam-log','exam-availability','exam-analytics'])assert.equal(canSeeWorkspaceItem({id,adminOnly:true},false,true),true);
 for(const id of ['exam-badal','exam-import','exam-controlling','exam-committee','exam-leave-approval','master-data'])assert.equal(canSeeWorkspaceItem({id,adminOnly:true},false,true),false);
});
