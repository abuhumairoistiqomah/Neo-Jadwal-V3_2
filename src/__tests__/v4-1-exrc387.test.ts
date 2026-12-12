import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {dateRange, classAvailableOn, temporaryStatus, visibleTemporaryClasses, normalTemporaryTimings, buildTemporarySlots, timingError, timeIntervalsOverlap, temporaryConflictWarnings, temporaryDisplayName} from '../domain/schedule/temporaryClasses';
import {buildEffectiveScheduleForDate} from '../domain/schedule/effectiveSchedule';
import type {ScheduleItem,JadwalInsidentalItem} from '../domain/models';
const mon='2026-12-14', tue='2026-12-15';
const c={id:'tmp',code:'TMP',display_name:'REMEDIAL IKHWAN',active_from:mon,active_until:tue,is_active:true};
const entries={[mon+'|3']:{subject:'Math',teacher_ids:['t','u']},[tue+'|1']:{subject:'English',teacher_ids:['t']}};
const timing=(start_time:string,end_time:string)=>({start_time,end_time});
test('inclusive active window, expiry, historical lookups, regular classes unaffected',()=>{assert.equal(classAvailableOn(c,'2026-12-13'),false);assert.equal(classAvailableOn(c,mon),true);assert.equal(classAvailableOn(c,tue),true);assert.equal(classAvailableOn(c,'2026-12-16'),false);assert.equal(temporaryStatus(c,'2026-12-13'),'Terjadwal');assert.equal(temporaryStatus(c,mon),'Aktif');assert.equal(temporaryStatus(c,'2026-12-16'),'Arsip');assert.deepEqual(visibleTemporaryClasses([c],[mon]),[c]);assert.deepEqual(visibleTemporaryClasses([c],['2026-12-16']),[]);assert.equal(classAvailableOn({},mon),true);});
test('date range includes both dates and rejects impossible date',()=>{assert.deepEqual(dateRange(mon,tue),[mon,tue]);assert.deepEqual(dateRange('2026-02-30','2026-03-01'),[]);assert.deepEqual(dateRange(tue,mon),[]);});
test('normal JP1–6, gender-specific JP2 and Friday clock',()=>{const i=normalTemporaryTimings('IKHWAN',mon),a=normalTemporaryTimings('AKHWAT',mon);assert.equal(i.length,6);assert.equal(i[0].start_time,'07:40');assert.equal(i[1].start_time,'08:40');assert.equal(a[1].start_time,'09:00');assert.equal(normalTemporaryTimings('AKHWAT','2026-12-18').length,5);});
test('sparse learning slots and team teaching; no JP0',()=>{const rows=buildTemporarySlots([mon,tue],'IKHWAN',null,entries);assert.deepEqual(rows.map(x=>[x.schedule_date,x.period,x.subject]),[[mon,3,'Math'],[tue,1,'English']]);assert.deepEqual(rows[0].teacher_ids,['t','u']);});
test('no session required for each active day; reject filled JP0',()=>{assert.deepEqual(buildTemporarySlots([mon,tue],'IKHWAN',null,{}),[]);assert.throws(()=>buildTemporarySlots([mon,tue],'IKHWAN',null,{[mon+'|0']:{subject:'Homeroom',teacher_ids:['t']}}),/di luar jumlah/);});
test('three custom learning periods; reject overlapping or invalid clock',()=>{const times=[timing('07:30','09:00'),timing('09:10','10:00'),timing('10:10','11:00')];assert.equal(timingError(times),null);const rows=buildTemporarySlots([mon,tue],'IKHWAN',times,entries);assert.equal(rows[0].start_time,'10:10');assert.ok(timingError([times[0],timing('08:20','09:30')]));assert.ok(timingError([times[0],timing('25:00','26:00')]));assert.equal(timingError([times[0]]),null);});
test('shortened JP count or dates cannot silently discard filled assignments',()=>{assert.throws(()=>buildTemporarySlots([mon,tue],'IKHWAN',[timing('07:00','07:30'),timing('07:30','08:30')],entries),/di luar jumlah/);assert.throws(()=>buildTemporarySlots([mon],'IKHWAN',null,entries),/di luar rentang/);});
test('name suffix, exact boundary is not a collision',()=>{assert.equal(temporaryDisplayName(' Remedial 1 ','IKHWAN'),'Remedial 1 IKHWAN');assert.equal(temporaryDisplayName('Remedial AKHWAT','AKHWAT'),'Remedial AKHWAT');assert.equal(timeIntervalsOverlap(timing('07:40','09:00'),timing('09:00','10:00')),false);assert.equal(timeIntervalsOverlap(timing('07:40','09:10'),timing('09:00','10:00')),true);});
const master:ScheduleItem={id:'m',kelas:'01 INTER 1 I',hari:'Senin',jam_ke:2,mulai:'08:40',selesai:'09:40',mapel:'Math',guru1:'Teacher A',guru2:'',guru3:'',guru4:'',guru5:'',guru6:'',kelasgabung:'Tidak',ruangan:'R1'};
test('actual-time conflict across unequal JP indices',()=>{const snapshot={schedules:[master],teachers:[],jadwalInsidental:[],logs:[],masterRuangan:[],kalenderAkademik:[]};const rows=[{schedule_date:mon,period:1,subject:'Remedial',teacher_ids:['t'],room_id:'R1',...timing('07:40','09:10')}];const warnings=temporaryConflictWarnings(rows,snapshot,[{id:'t',full_name:'Teacher A'}]);assert.equal(warnings.length,2);assert.ok(warnings.some(x=>x.includes('Teacher A')));});
test('dated-only addition has no next-week occurrence, no master mutation',()=>{const inc:JadwalInsidentalItem={...master,id:'i',kelas:c.display_name,tanggal:mon,jam_ke:1,mapel:'Math',mulai:'07:40',selesai:'08:40',replaceTeachers:true};const args={schedules:[master],jadwalInsidental:[inc]};assert.ok(buildEffectiveScheduleForDate({...args,date:mon}).some(r=>r.kelas===c.display_name&&r.jam_ke===1));assert.ok(!buildEffectiveScheduleForDate({...args,date:'2026-12-21'}).some(r=>r.kelas===c.display_name));assert.equal(master.kelas,'01 INTER 1 I');});
test('SQL has ADMIN-only atomic dated creation and required JP0; historical rows retained',()=>{const sql=readFileSync('supabase/migrations/202612120002_v4_1_exrc387_temporary_classes.sql','utf8');assert.match(sql,/current_user_has_role\('ADMIN'\)/);assert.match(sql,/TEMPORARY_CLASS_JP0_REQUIRED/);assert.match(sql,/TEMPORARY_CLASS_DATED_ONLY/);assert.match(sql,/ejadwal_publish_dated_schedule_import_v4\(payload,'\[\]'::jsonb/);assert.match(sql,/active_from,active_until from public.classes/);assert.doesNotMatch(sql,/delete from public.classes/i);});
import {isBadalTeachingSlot} from '../domain/inval/badalWorkload';
import {datedMatrixScope} from '../domain/datedScheduleImport';
test('JP0 is excluded from teaching workload, but time conflicts with a duty are visible',()=>{assert.equal(isBadalTeachingSlot(0,'Homeroom'),false);assert.equal(isBadalTeachingSlot(1,'Math'),true);const snapshot={schedules:[{...master,jam_ke:0,mulai:'07:00',selesai:'07:40',mapel:'Homeroom'}],teachers:[],jadwalInsidental:[],logs:[],masterRuangan:[],kalenderAkademik:[]};const rows=[{schedule_date:mon,period:1,subject:'Math',teacher_ids:['t'],...timing('07:30','08:00')}];assert.equal(temporaryConflictWarnings(rows,snapshot,[{id:'t',full_name:'Teacher A'}]).length,1);});
test('dated mass import scope rejects an archived class outside its window',()=>{const matrix=[['','Senin'],['','','REMEDIAL IKHWAN'],[1,'07:40–08:40','']];const result=datedMatrixScope(matrix,{1:'2026-12-21'},[c],[],'matrix');assert.equal(result.clear.length,0);assert.equal(result.issues[0]?.code,'UNKNOWN_CLASS_SCOPE');assert.equal(datedMatrixScope(matrix,{1:mon},[c],[],'matrix').clear.length,1);});

import {compareScheduleDataSnapshots,compareScheduleDataSnapshotSections} from '../domain/schedule/snapshotParity';
import type {ScheduleDataSnapshot} from '../infrastructure/repositories/scheduleRepository';
const emptySnapshot: ScheduleDataSnapshot = {teachers:[],schedules:[],logs:[],jadwalInsidental:[],masterRuangan:[],kalenderAkademik:[]};
test('snapshot parity treats absent temporaryClasses as an empty list for legacy snapshots',()=>{
  assert.equal(compareScheduleDataSnapshots(emptySnapshot,{...emptySnapshot,temporaryClasses:[]}).ok,true);
});
test('snapshot parity detects missing temporary classes and changed dates or active state',()=>{
  const expected={...emptySnapshot,temporaryClasses:[c]};
  for(const actual of [emptySnapshot,{...expected,temporaryClasses:[{...c,active_until:'2026-12-16'}]},{...expected,temporaryClasses:[{...c,is_active:false}]}]) {
    const result=compareScheduleDataSnapshots(expected,actual);
    assert.equal(result.ok,false);
    assert.equal(result.sections.find(s=>s.section==='temporaryClasses')?.ok,false);
  }
});
test('temporary class parity ignores persistence ID, preserves consumer fields and counts duplicates',()=>{
  const expected={...emptySnapshot,temporaryClasses:[c]};
  const actual={...expected,temporaryClasses:[{...c,id:'other'}]};
  assert.equal(compareScheduleDataSnapshotSections(expected,actual,['temporaryClasses']).ok,true);
  assert.equal(compareScheduleDataSnapshots(expected,{...expected,temporaryClasses:[c,c]}).ok,false);
});
