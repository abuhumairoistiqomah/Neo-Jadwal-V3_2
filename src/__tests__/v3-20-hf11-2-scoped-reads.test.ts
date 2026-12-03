import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFileSync } from 'node:fs';
import { SupabasePublicScheduleRepository } from '../infrastructure/repositories/supabasePublicScheduleRepository';
import { mapRelationalScheduleRows, type RelationalScheduleRows } from '../infrastructure/repositories/supabaseScheduleMappers';
import { buildTeacherLeaveSlots } from '../domain/leaveRequest';

type Client = ReturnType<NonNullable<ConstructorParameters<typeof SupabasePublicScheduleRepository>[0]>>;
const date = '2026-12-03'; // Thursday
const full: RelationalScheduleRows & {normalTeachingBlocks: unknown[]} = {
  teachers: [{id:'t1',full_name:'Guru A',additional_task:'Wali Kelas',notes:'Kelas A'},{id:'t2',full_name:'Guru B'}],
  classes: [{id:'c1',code:'A',display_name:'Kelas A'},{id:'c2',code:'B',display_name:'Kelas B'}],
  rooms: [{id:'r1',name:'Ruang A'}],
  scheduleMaster: [
    {id:'s1',class_id:'c1',day_of_week:4,period:2,subject:'Math'},
    {id:'s2',class_id:'c2',day_of_week:4,period:6,subject:'Science'},
    {id:'s3',class_id:'c1',day_of_week:5,period:5,subject:'English'},
    {id:'s4',class_id:'c2',day_of_week:4,period:4,subject:'Arabic'},
  ],
  scheduleTeachers:[{schedule_id:'s1',position:1,teacher_id:'t1'},{schedule_id:'s2',position:1,teacher_id:'t2'},{schedule_id:'s3',position:1,teacher_id:'t1'},{schedule_id:'s4',position:1,teacher_id:'t2'}],
  scheduleIncidentals:[{id:'i1',schedule_date:date,class_id:'c1',period:2,override_subject:'Physics'},{id:'i2',schedule_date:'2026-12-04',class_id:'c2',period:1,override_subject:'History'}],
  incidentalTeacherOverrides:[{incidental_id:'i1',position:1,action:'SET',teacher_id:'t1'},{incidental_id:'i2',position:1,action:'SET',teacher_id:'t2'}],
  academicEvents:[{id:'e1',date_start:'2026-12-01',date_end:date,event_name:'Ujian',event_type:'Kegiatan',scope:'CLASS',class_id:'c2',period_start:4,period_end:4},{id:'e2',date_start:'2026-12-04',date_end:'2026-12-04',event_name:'Libur',event_type:'Libur',scope:'ALL'}],
  coverageSlots:[{id:'l1',schedule_date:date,class_id:'c1',period:1,absent_teacher_id:'t1',substitute_teacher_id:'t2',status:'ASSIGNED'},{id:'l2',schedule_date:'2026-12-04',class_id:'c2',period:2,absent_teacher_id:'t2',status:'ASSIGNED'}],
  learningTasks:[{id:'task1',coverage_slot_id:'l1',description:'Latihan'}], taskResources:[{id:'res1',task_id:'task1',resource_type:'LINK',url:'https://example.org'}],normalTeachingBlocks:[],
};
function scopedDay(): typeof full {
  return {...full,rooms:[],scheduleMaster:full.scheduleMaster.filter(m=>m.day_of_week===4),scheduleTeachers:full.scheduleTeachers.filter(t=>t.schedule_id!=='s3'),scheduleIncidentals:full.scheduleIncidentals.slice(0,1),incidentalTeacherOverrides:full.incidentalTeacherOverrides.slice(0,1),academicEvents:full.academicEvents.slice(0,1),coverageSlots:full.coverageSlots.slice(0,1),learningTasks:[],taskResources:[]};
}
function mock(responses: Array<{data:unknown;error: {code:string;message:string}|null}>) {
  const calls: Array<{name:string;args:unknown}> = [];
  const repo=new SupabasePublicScheduleRepository(()=>({rpc:async(name:string,args:unknown)=>{calls.push({name,args}); const r=responses.shift(); if(!r) throw Error('Unexpected RPC'); return r;}} as unknown as Client));
  return {repo,calls};
}
test('leave form day scope requests v5 with explicit day and no optional private data',async()=>{
  const {repo,calls}=mock([{data:scopedDay(),error:null}]);
  const {snapshot}=await repo.loadLeaveDay(date,{force:true});
  assert.deepEqual(calls,[{name:'ejadwal_public_schedule_scope_v5',args:{p_start:date,p_end:date,p_leave_only:true}}]);
  assert.equal(snapshot.schedules.length,3); assert.equal(snapshot.logs.length,1);
  assert.equal(snapshot.logs[0].tugas,undefined);
});
test('day-scoped fixture preserves leave-slot parity, school-wide FREE JP and incidental override',()=>{
  const a=mapRelationalScheduleRows(full), b=mapRelationalScheduleRows(scopedDay());
  const slots=(s:typeof a,teacherName:string)=>buildTeacherLeaveSlots({teacherName,teacher:s.teachers.find(t=>t.nama===teacherName),scheduleDate:date,schedules:s.schedules,jadwalInsidental:s.jadwalInsidental,logs:s.logs,kalenderAkademik:s.kalenderAkademik});
  for(const teacher of a.teachers) assert.deepEqual(slots(a,teacher.nama),slots(b,teacher.nama));
  const t=slots(b,'Guru A');
  assert.equal(t.find(x=>x.period===2)?.subject,'Physics');
  assert.equal(t.find(x=>x.period===6)?.periodType,'FREE');
  assert.ok(!t.some(x=>x.period===1));
});
test('full public reads use v5 without a date and preserve instructional tasks',async()=>{
  const {repo,calls}=mock([{data:full,error:null}]);
  const {snapshot}=await repo.loadPublicState({force:true});
  assert.deepEqual(calls,[{name:'ejadwal_public_schedule_scope_v5',args:{p_start:null,p_end:null,p_leave_only:false}}]);
  assert.match(snapshot.logs[0].tugas||'',/Latihan/);
});
test('missing RPC falls back to live v4, never to local data',async()=>{
  const {repo,calls}=mock([{data:null,error:{code:'PGRST202',message:'not found'}},{data:full,error:null}]);
  const {snapshot}=await repo.loadLeaveDay(date,{force:true});
  assert.equal(calls.length,2);assert.equal(calls[1].name,'ejadwal_public_schedule_snapshot_v4');assert.equal(snapshot.schedules.length,4);
});
test('permission, timeout and malformed response fail closed, no v4 retry',async()=>{
  for(const code of ['42501','57014','42883']){
    const {repo,calls}=mock([{data:null,error:{code,message:'denied'}}]);
    await assert.rejects(repo.loadLeaveDay(date,{force:true}),/denied/);assert.equal(calls.length,1);
  }
  const {repo,calls}=mock([{data:{teachers:[]},error:null}]);
  await assert.rejects(repo.loadLeaveDay(date,{force:true}),/kehilangan classes/);assert.equal(calls.length,1);
});
test('scoped range endpoint is separate from shell and leave mode',async()=>{
  const {repo,calls}=mock([{data:full,error:null}]);
  await repo.loadDateRange('2026-11-30','2026-12-04',{force:true});
  assert.deepEqual(calls[0].args,{p_start:'2026-11-30',p_end:'2026-12-04',p_leave_only:false});
});
test('SQL explicit projection scopes before serialization; retains security boundary and v4 rollback',()=>{
  const sql=readFileSync('supabase/migrations/202612030004_v3_20_hf11_2_public_schedule_scope.sql','utf8');
  assert.match(sql,/p_end-p_start > 6/);assert.match(sql,/schedule_date between p_start and p_end/);assert.match(sql,/date_start <= p_end and date_end >= p_start/);
  assert.match(sql,/null::text as whatsapp_e164/);assert.match(sql,/not p_leave_only and cs.schedule_date >=/);assert.match(sql,/not p_leave_only and lt.deleted_at is null/);
  assert.doesNotMatch(sql,/employee_id|grant select|leave_requests|ejadwal_public_schedule_snapshot_v[1234]\(/i);
  assert.match(sql,/revoke all on function public\.ejadwal_public_schedule_scope_v5\(date,date,boolean\) from public/);
});
test('form ignores old-date response, preserves fingerprints and live submit guard',()=>{
  const form=readFileSync('src/components/LeaveRequestForm.tsx','utf8');
  assert.match(form,/if \(cancelled\) return/);assert.match(form,/freshSchedule\?\.date === scheduleDate/);assert.match(form,/freshSchedule\.date !== scheduleDate/);assert.match(form,/lastSlotSignatures/);assert.match(form,/freshSchedule\.teachers\.find/);
});
