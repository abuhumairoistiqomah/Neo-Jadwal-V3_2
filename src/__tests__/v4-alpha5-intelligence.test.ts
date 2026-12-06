import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {matchingSharedMasterIds, type SharedMasterTarget} from '../domain/schedule/quickEditSharedSession';
import {rankScheduleEditorTeachers} from '../domain/scheduleEditorCandidate';
import {detectScheduleConflicts} from '../domain/scheduleConflicts';
import type {ScheduleItem} from '../domain/models';
import {en,ar} from '../i18n/translations';
const teachers=[{id:'s',full_name:'Syaikh Ali',short_name:'Ali'},{id:'a',full_name:'Guru A',legacy_name:'A'},{id:'b',full_name:'Guru B'}];
const target:SharedMasterTarget={dayName:'Kamis',period:3,classNames:['09 MQ IKHWAN'],subject:'Tahsin Syaikh',roomId:'LABKOM',startTime:'09:40',endTime:'10:40',teacherIds:['s','a'],combined:true};
const row=(patch:Partial<ScheduleItem>={}):ScheduleItem=>({id:'r7',kelas:'07 MQ IKHWAN',hari:'Kamis',jam_ke:3,mapel:'Tahsin Syaikh',mulai:'09:40:00',selesai:'10:40:00',guru1:'A',guru2:'Ali',guru3:'',guru4:'',guru5:'',guru6:'',kelasgabung:'Ya',ruangan:'LABKOM',...patch});
const match=(rows:ScheduleItem[],t=target)=>[...matchingSharedMasterIds(rows,teachers,t)];
const read=(file:string)=>readFileSync(file,'utf8');
const component=(n:string)=>read(`src/components/${n}.tsx`);
test('three MQ classes can share a single combined room/session; teacher order and aliases do not create false conflicts',()=>{
 const peers=[row(),row({id:'r8',kelas:'08 MQ IKHWAN',guru1:'Syaikh Ali',guru2:'Guru A'})];
 assert.deepEqual(match(peers),['r7','r8']);
 const candidates=rankScheduleEditorTeachers({teachers,classNames:target.classNames,schedules:peers,editingScheduleIds:match(peers),dayName:target.dayName,period:target.period,targetClassMode:'COMBINED'});
 assert.ok(candidates.filter(c=>target.teacherIds.includes(c.teacher.id)).every(c=>!c.hasConflict));
 const canonical=peers.map(p=>({...p,guru1:'Syaikh Ali',guru2:'Guru A'}));
 assert.ok(!detectScheduleConflicts([...canonical,row({id:'r9',kelas:'09 MQ IKHWAN',guru1:'Syaikh Ali',guru2:'Guru A'})]).some(c=>c.kind==='ROOM'));
});
test('different class mode, subject, venue, time, teacher set or slot cannot establish shared room',()=>{
 for(const patch of [{kelasgabung:'Tidak'},{kelasgabung:'Bergantian'},{mapel:'Math'},{ruangan:'R2'},{mulai:'09:45'},{selesai:'10:45'},{guru2:'Guru B'},{guru3:'Guru B'},{hari:'Rabu'},{jam_ke:4},{kelas:'09 MQ IKHWAN'},{guru2:'Unknown'}]) assert.deepEqual(match([row(patch)]),[],JSON.stringify(patch));
 assert.deepEqual(match([row()],{...target,combined:false}),[]);
 assert.deepEqual(match([row()],{...target,teacherIds:[]}),[]);
 assert.deepEqual(match([row()],{...target,teacherIds:['s','s','a']}),[]);
 assert.deepEqual(match([row()],{...target,roomId:''}),[]);
});
test('ambiguous teacher alias and same class with leading-zero variant do not get exemption',()=>{
 assert.equal(matchingSharedMasterIds([row()], [...teachers,{id:'another',full_name:'Ali'}],target).size,0);
 assert.deepEqual(match([row({kelas:'9 MQ IKHWAN'})]),[]);
});
test('an unrelated competing room occupant still requires conflict handling',()=>{
 const rows=[row(),row({id:'r8',kelas:'08 MQ IKHWAN'}),row({id:'unrelated',kelas:'05 INTER',mapel:'Science',guru1:'Guru B',guru2:'',kelasgabung:'Tidak'})];
 const ids=matchingSharedMasterIds(rows,teachers,target);
 assert.deepEqual([...ids],['r7','r8']);
 assert.deepEqual(rows.filter(r=>r.ruangan===target.roomId&&!ids.has(r.id)).map(r=>r.id),['unrelated']);
});
test('frontend Quick Edit only exempts shared rows in permanent mode; existing class blocker and warning confirmation stay',()=>{
 const ui=component('ScheduleQuickEditor');
 assert.match(ui,/mutationMode === "PERMANENT" && context\s*\? matchingSharedMasterIds/);
 assert.match(ui,/\.\.\.sharedMasterIds/);assert.match(ui,/!sharedMasterIds.has\(schedule.id\)/);
 assert.match(ui,/classNames.has\(normalizeImportKey\(schedule.kelas\)\)/);assert.match(ui,/hardConflicts.length\) return setError/);assert.match(ui,/window.confirm/);
});
test('SQL keeps same RPC signature, ADMIN check, real class/room blocker, confirmation, audit and ACL',()=>{
 const sql=read('supabase/migrations/202612030007_v4_alpha05_combined_quick_edit.sql');
 for(const token of ['ADMIN_REQUIRED','CLASS_SLOT_CONFLICT','ROOM_SLOT_CONFLICT','TEACHER_SLOT_CONFLICT_CONFIRM_REQUIRED','SCHEDULE_MASTER_QUICK_EDIT','shared_room_schedule_ids','sm.start_time is not distinct from p_start_time','sm.end_time is not distinct from p_end_time','array_agg(distinct x.teacher_id order by x.teacher_id)','x.teacher_id is null',"v_mode = 'COMBINED'","= 'COMBINED'",'grant execute on function public.ejadwal_update_schedule_master_v4']) assert.ok(sql.includes(token),token);
 assert.equal((sql.match(/and not \(sm.id = any\(v_shared_ids\)\)/g)||[]).length,2);
 assert.ok(sql.indexOf('CLASS_SLOT_CONFLICT:%')<sql.indexOf('into v_shared_ids'));
 assert.ok(read('SQL_VERIFY_V4_ALPHA05_COMBINED_QUICK_EDIT.sql').includes("'PASS'"));
 assert.doesNotMatch(read('SQL_ROLLBACK_V4_ALPHA05_COMBINED_QUICK_EDIT.sql'),/v_shared_ids/);
});
test('Badal workflow numbers have dedicated CSS; translations are not constrained to circles',()=>{
 const css=read('src/index.css'),ui=component('InputGuruPengganti');
 assert.match(ui,/neo-op-step-number/);assert.match(ui,/neo-op-step-label/);assert.match(css,/\.neo-op-steps li>\.neo-op-step-number/);assert.doesNotMatch(css,/\.neo-op-steps li>span/);assert.match(css,/\.neo-op-steps \.neo-op-step-label[^}]+width:auto/);
});
test('technical hints support pointer, focus, touch, dismissal, portal, and printing without network',()=>{
 const ui=component('ui/InfoHint'), css=read('src/index.css');
 for(const token of ['onPointerEnter','onFocus','onClick','Escape','pointerdown','createPortal','aria-describedby','neo-info-print']) assert.ok(ui.includes(token),token);
 assert.doesNotMatch(ui,/fetch\(|\.rpc\(/);assert.match(css,/@media print[^\n]+neo-info-print/);
 for(const n of ['ManagementAnalytics','ManagementLeaveDaysAnalytics','TeacherIndividualStatistics','TeacherV319OperationalSummary']) assert.match(component(n),/<InfoHint>/);
 assert.match(component('ManagementAnalytics'),/permissionPatternError && <p role="alert"/);
 assert.match(component('TeacherIndividualStatistics'),/unmatchedHistoricalLeaveJp>0/);
 assert.match(component('ManagementLeaveDaysAnalytics'),/role="status"/);
});
test('new interface labels have both language dictionary entries',()=>{
 for(const k of ['Informasi teknis','Ruangan bersama — kelas gabung','Satu sesi dengan mapel, guru, ruangan dan waktu yang sama.','Jenis Ketidaktersediaan Mengajar','Beban Operasional Guru']){assert.ok(en[k],k);assert.ok(ar[k],k);}
});
