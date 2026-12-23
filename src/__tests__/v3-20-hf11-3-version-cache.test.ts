import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFileSync } from 'node:fs';
import { parseScheduleReadVersion, reusableVersionedMaster, snapshotVersionChanged, canAutoRefreshVersion, VERSION_MASTER_MAX_AGE_MS, VERSION_POLL_MS } from '../domain/schedule/versionCache';
import { SupabaseScheduleVersionRepository } from '../infrastructure/repositories/supabaseScheduleVersionRepository';
import { SupabasePublicScheduleRepository } from '../infrastructure/repositories/supabasePublicScheduleRepository';

const v={master:'a'.repeat(32),operational:'b'.repeat(32),school_date:'2026-12-03'};
const owner='u:ADMIN:2026-12-03';
const rows={teachers:[]};
const stamp={owner,loadedAt:1000,rows,version:v};
const fresh={...v,operational:'c'.repeat(32)};
test('version parsing is strict and rejects missing/malformed version responses',()=>{
  assert.deepEqual(parseScheduleReadVersion(v),v);
  for (const x of [null,{},[],{...v,master:123},{...v,operational:'wrong'},{...v,school_date:null}]) assert.equal(parseScheduleReadVersion(x),null);
});
test('operational token changes preserve master reuse beyond the old 30-second TTL',()=>{
  assert.equal(reusableVersionedMaster(stamp,owner,61000,fresh,v.school_date),rows);
  assert.equal(reusableVersionedMaster(stamp,owner,1000+VERSION_MASTER_MAX_AGE_MS-1,v,v.school_date),rows);
});
test('master token change, missing token, different identity/role/day or expired stamp force full read',()=>{
  const reuse=(ver:typeof v|null,who=owner,now=61000,date=v.school_date)=>reusableVersionedMaster(stamp,who,now,ver,date);
  assert.equal(reuse({...v,master:'d'.repeat(32)}),undefined);
  assert.equal(reuse(null),undefined);
  assert.equal(reuse(v,'other:ADMIN:2026-12-03'),undefined);
  assert.equal(reuse(v,'u:WAKASEK:2026-12-03'),undefined);
  assert.equal(reuse(v,owner,1000+VERSION_MASTER_MAX_AGE_MS),undefined);
  assert.equal(reuse(v,owner,999),undefined);
  assert.equal(reuse({...v,school_date:'2026-12-04'},owner,61000,'2026-12-04'),undefined);
  assert.equal(reusableVersionedMaster({...stamp,version:null},owner,61000,v,v.school_date),undefined);
});
test('snapshot invalidation checks both groups, school date, scope and missing stamp',()=>{
  const s={scope:'public' as const,version:v};
  assert.equal(snapshotVersionChanged(s,'public',v),false);
  assert.equal(snapshotVersionChanged(s,'public',fresh),true);
  assert.equal(snapshotVersionChanged(s,'public',{...v,master:'d'.repeat(32)}),true);
  assert.equal(snapshotVersionChanged(s,'public',{...v,school_date:'2026-12-04'}),true);
  assert.equal(snapshotVersionChanged(s,'staff',v),true);
  assert.equal(snapshotVersionChanged(null,'public',v),true);
});
test('only specified guest views auto-refresh; edits, dashboard task actions and staff never auto-remount',()=>{
  assert.equal(VERSION_POLL_MS,60000);
  assert.equal(canAutoRefreshVersion('public','jadwal-lengkap'),true);
  assert.equal(canAutoRefreshVersion('public','jadwal-kelas'),true);
  for(const page of ['dashboard','ajukan-izin','lengkapi-tugas','input-pengganti','management-analytics','teacher-statistics','jadwal-ruangan']) assert.equal(canAutoRefreshVersion('public',page),false);
  assert.equal(canAutoRefreshVersion('staff','jadwal-lengkap'),false);
});
type Client=ReturnType<NonNullable<ConstructorParameters<typeof SupabasePublicScheduleRepository>[0]>>;
function client(responses:Array<{data:unknown;error:{code:string;message:string}|null}>) {
  const calls:string[]=[];
  const get=()=>({rpc:async(name:string)=>{calls.push(name);const r=responses.shift();if(!r)throw Error('offline');return r;}} as unknown as Client);
  return {calls,get};
}
const full={teachers:[],classes:[],rooms:[],scheduleMaster:[],scheduleTeachers:[],scheduleIncidentals:[],incidentalTeacherOverrides:[],academicEvents:[],coverageSlots:[],learningTasks:[],taskResources:[],normalTeachingBlocks:[]};
test('version-only RPC uses fresh network response and fails safely with no reusable token',async()=>{
  const {calls,get}=client([{data:v,error:null},{data:fresh,error:null},{data:null,error:{code:'PGRST202',message:'missing'}},{data:{},error:null}]);
  const repo=new SupabaseScheduleVersionRepository(get);
  assert.deepEqual(await repo.read(),v);assert.deepEqual(await repo.read(),fresh);
  assert.equal(await repo.read(),null);assert.equal(await repo.read(),null);assert.equal(await repo.read(),null);
  assert.deepEqual(calls,Array(5).fill('ejadwal_schedule_read_versions_v1'));
});
test('versioned public snapshot reads sanitized envelope in one request, no extra version call',async()=>{
  const {calls,get}=client([{data:{version:v,snapshot:full},error:null}]);
  const result=await new SupabasePublicScheduleRepository(get).loadVersionedPublicState({force:true});
  assert.deepEqual(result?.version,v);assert.deepEqual(result?.snapshot.teachers,[]);
  assert.deepEqual(calls,['ejadwal_public_schedule_versioned_snapshot_v2']);
});
test('missing public wrapper is distinguished from timeout or malformed snapshot; no stale fallback',async()=>{
  const {get,calls}=client([{data:null,error:{code:'PGRST202',message:'missing'}},{data:full,error:null}]);
  const repo=new SupabasePublicScheduleRepository(get);
  assert.equal(await repo.loadVersionedPublicState({force:true}),null);
  assert.deepEqual((await repo.loadPublicState({force:true})).snapshot.teachers,[]);
  assert.deepEqual(calls,['ejadwal_public_schedule_versioned_snapshot_v2','ejadwal_public_schedule_scope_v5']);
  const bad=client([{data:null,error:{code:'57014',message:'timeout'}},{data:{version:v,snapshot:{}},error:null},{data:{version:null,snapshot:full},error:null}]);
  const r=new SupabasePublicScheduleRepository(bad.get);
  await assert.rejects(r.loadVersionedPublicState({force:true}),/timeout/);
  await assert.rejects(r.loadVersionedPublicState({force:true}),/kehilangan teachers/);
  assert.equal((await r.loadVersionedPublicState({force:true}))?.version,null);
});
test('migration includes every snapshot source, transactional statement triggers and sanitized wrapper',()=>{
  const sql=readFileSync('supabase/migrations/202612030006_v3_20_hf11_3_version_cache.sql','utf8');
  for(const table of ['teachers','classes','rooms','schedule_master','schedule_master_teachers','schedule_incidentals','schedule_incidental_teacher_overrides','academic_events','coverage_slots','learning_tasks','task_resources','substitute_constraints']) assert.ok(sql.includes(`'${table}'`),table);
  assert.match(sql,/after insert or update or delete or truncate.*for each statement/);
  assert.match(sql,/enable row level security/);assert.match(sql,/revoke all on table public\.ejadwal_cache_versions from public, anon, authenticated/);
  assert.match(sql,/language sql stable security invoker/);assert.match(sql,/public\.ejadwal_public_schedule_scope_v5\(null::date,null::date,false\)/);
  assert.doesNotMatch(sql,/grant select|schedule_versions\s*\(/i);
});
test('App keeps manual full refresh, role guard, visible-only polling, request generation and background update',()=>{
  const app=readFileSync('src/App.tsx','utf8');
  assert.match(app,/reusableVersionedMaster<StableScheduleRows>/);
  assert.match(app,/context\.roles\.some/);
  assert.match(app,/loadVersionedPublicState\(\{ force, from \}\)/);
  assert.match(app,/document\.visibilityState !== "visible"/);
  assert.match(app,/requestId !== snapshotRequestRef\.current/);
  assert.match(app,/if \(!background\) \{ setVersionNotice\(false\); setSnapshotLoading\(true\); \}/);
  assert.match(app,/canAutoRefreshVersion\(scope, activePage\)\) await refreshPublicSupabase\(true, true\)/);
  assert.match(app,/isAdmin \? refreshFromSupabase\(\) : refreshPublicSupabase\(true\)/);
  assert.match(app,/window\.clearInterval\(timer\)/);
});
