import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {buildParentSchedule,renderParentScheduleHtml} from '../domain/schedule/parentScheduleExport';
import {buildPdfTimetable,renderParentSchedulePdf} from '../domain/schedule/parentSchedulePdf';
import {buildClassWeekMap} from '../domain/schedule/classWeek';
import type {ScheduleItem,KalenderAkademikItem} from '../domain/models';
import {MANAGEMENT_LEAVE_WHATSAPP,buildManagementLeavePermissionMessage} from '../domain/whatsappTemplates';
const dates=[{name:'Senin',dateStr:'2026-12-14'},{name:'Selasa',dateStr:'2026-12-15'},{name:'Rabu',dateStr:'2026-12-16'},{name:'Jumat',dateStr:'2026-12-18'}];
const model=(cls:string,temporary=false)=>{
 const row=(hari:string,jam_ke:number,mulai:string,selesai:string):ScheduleItem=>({id:`${hari}:${jam_ke}`,kelas:cls,hari,jam_ke,mulai,selesai,mapel:'Math',guru1:'A',guru2:'',guru3:'',guru4:'',guru5:'',guru6:'',kelasgabung:'Tidak'});
 const event:KalenderAkademikItem={id:'e',nama_kegiatan:'Pulang Cepat',tipe:'Pulang Cepat',tanggal_mulai:'2026-12-14',tanggal_selesai:'2026-12-14',cakupan:'Semua',jp_mulai:6,jp_selesai:6};
 const schedules=[row('Senin',5,'13:00','14:00'),row('Selasa',6,'14:00','15:00'),row('Rabu',6,'14:00','15:00'),row('Jumat',3,'09:30','10:30'),row('Jumat',4,'13:00','14:00')];
 return buildParentSchedule({className:cls,temporary,days:dates,week:buildClassWeekMap({referenceDate:dates[0].dateStr,className:cls,schedules,kalenderAkademik:[event]}),teacherName:n=>n,roomName:n=>n,breaksForDay:()=>[],calendarEmptySlots:(day)=>day==='Senin'?[{period:6,timeRange:'14:00 - 14:20',event}]:[]});
};
test('01/02 all programs and genders: imported 15:00 and calendar 14:20 resolve to one JP6 grid row',()=>{
 for(const cls of ['01 INTER 1 I','02 INTER 2 A','01 MQ IKHWAN','02 MQ AKHWAT','01 AE 1 I','02 AE 1 A']){
  const m=model(cls);const rows=buildPdfTimetable(m)[0].rows.filter(r=>r.period===6);
  assert.equal(rows.length,1,cls);assert.equal(rows[0].end,'14:20');assert.equal(rows[0].cells[0][0].calendarType,'Pulang Cepat');assert.equal(rows[0].cells[1][0].title,'Math');
  assert.ok(m.days.every(d=>d.rows.every(r=>!r.end||r.end<=(d.name==='Jumat'?'10:20':'14:20'))));
  const pdf=new TextDecoder().decode(renderParentSchedulePdf(m));assert.ok(!pdf.includes(Buffer.from('14:00–15:00','latin1').toString('hex')));assert.doesNotMatch(renderParentScheduleHtml(m),/15:00|10:30/);
 }
});
test('Friday grade 1/2 JP3 ends at 10:20 and later sessions do not appear',()=>{const m=model('01 INTER 1 I');const g=buildPdfTimetable(m).at(-1)!;assert.deepEqual(g.rows.map(r=>[r.period,r.end]),[[3,'10:20']]);});
test('upper grades and temporary classes preserve actual clocks',()=>{for(const m of [model('03 INTER 1 I'),model('01 INTER 1 I',true)]){assert.ok(m.days[1].rows.some(r=>r.end==='15:00'));assert.ok(m.days[3].rows.some(r=>r.end==='10:30'));}});
const form=readFileSync('src/components/LeaveRequestForm.tsx','utf8');
const repo=readFileSync('src/infrastructure/repositories/supabasePublicLeaveRepository.ts','utf8');
const sql=readFileSync('supabase/migrations/202612140001_v4_1_exrc38105_leave_wa.sql','utf8');
test('public submission waits for recorded receipt before navigation, no prior screenshot or standalone WA button',()=>{assert.match(form,/await repository\.submit\(payload,health\)[\s\S]*await finishSubmittedRequest\(submitted\)[\s\S]*window\.location\.assign\(target\)/);assert.doesNotMatch(form,/Hubungi Manajemen via WA|evidenceModalOpen|createEvidenceDraft|evidenceFile/);assert.match(form,/href=\{managementWaUrl\}/);assert.match(form,/submitInFlight\.current/);assert.match(repo,/row.status!==['"]SUBMITTED['"]/);assert.match(form,/Kode pengajuan: \$\{submitted.requestCode\}/);});
test('WhatsApp management number and existing duration template unchanged',()=>{assert.equal(MANAGEMENT_LEAVE_WHATSAPP,'6281325245959');assert.match(buildManagementLeavePermissionMessage({reason:'Sakit',scheduleDate:dates[0].dateStr,requestType:'PARTIAL',selectedPeriods:[2,3]}),/2 JP \(JP 2, 3\)/);assert.match(form,/https:\/\/wa\.me\/\$\{MANAGEMENT_LEAVE_WHATSAPP\}/);});
test('public RPC records pending only, normalizes slots, preserves existing staff authorization and evidence guard',()=>{assert.match(sql,/ejadwal_normalize_leave_workday_v320/);assert.match(sql,/ejadwal_submit_public_leave_request_v3\(/);assert.match(sql,/WHERE id=v_id AND status='SUBMITTED'/);assert.match(sql,/PUBLIC_LEAVE_WA_SUBMITTED/);assert.match(sql,/pg_advisory_xact_lock/);assert.doesNotMatch(sql,/ejadwal_decide_leave_request\(|DROP TRIGGER|p_approve_now/);assert.match(sql,/GRANT EXECUTE ON FUNCTION public\.ejadwal_submit_public_leave_wa_v1[^;]+TO anon,authenticated/);assert.match(form,/submitStaffLeaveRequest\(payload,staffApproveNow,staffOralNote,health\)/);});
