import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFileSync } from 'node:fs';
import { createReadFlight, measureRead } from '../infrastructure/supabase/readPerformance';
import { reusableMaster, MASTER_REUSE_MS } from '../domain/schedule/refreshPolicy';
import { SupabaseScheduleRepository } from '../infrastructure/repositories/supabaseScheduleRepository';

function deferred<T>() {
  let resolve!: (v: T) => void;
  let reject!: (e: Error) => void;
  const promise = new Promise<T>((yes, no) => { resolve = yes; reject = no; });
  return { promise, resolve, reject };
}

test('single-flight shares only concurrent reads with identical key; completed responses are never cached', async () => {
  const run = createReadFlight<number>();
  const d = deferred<number>();
  let calls = 0;
  const first = run('date1', () => { calls++; return d.promise; });
  const second = run('date1', () => { calls++; return Promise.resolve(2); });
  assert.equal(first, second);
  const other = run('date2', async () => { calls++; return 3; });
  d.resolve(1);
  assert.deepEqual(await Promise.all([first, second, other]), [1,1,3]);
  assert.equal(await run('date1', async () => { calls++; return 4; }),4);
  assert.equal(calls,3);
});

test('forced refresh cannot reuse an older in-flight request or be cleared by its completion', async () => {
  const run = createReadFlight<number>();
  const old = deferred<number>(), next = deferred<number>();
  const a = run('shell', () => old.promise);
  const b = run('shell', () => next.promise, true);
  assert.notEqual(a,b);
  old.resolve(1); await a;
  assert.equal(run('shell', async () => 9), b);
  next.resolve(2); assert.equal(await b,2);
});

test('read errors are not cached; retry succeeds', async () => {
  const run = createReadFlight<number>();
  await assert.rejects(run('shell', async () => { throw Error('offline'); }), /offline/);
  assert.equal(await run('shell', async () => 7),7);
});

test('stable master is reused only within fixed TTL, same staff scope and school day', () => {
  const rows = { teachers: [] };
  const stamp = { owner:'u:ADMIN:2026-12-03', loadedAt:1000, rows };
  assert.equal(reusableMaster(stamp,stamp.owner,1000),rows);
  assert.equal(reusableMaster(stamp,stamp.owner,1000+MASTER_REUSE_MS-1),rows);
  assert.equal(reusableMaster(stamp,stamp.owner,1000+MASTER_REUSE_MS),undefined);
  assert.equal(reusableMaster(stamp,'u:WAKASEK:2026-12-03',1001),undefined);
  assert.equal(reusableMaster(stamp,'other:ADMIN:2026-12-03',1001),undefined);
  assert.equal(reusableMaster(stamp,'u:ADMIN:2026-12-04',1001),undefined);
  assert.equal(reusableMaster(stamp,stamp.owner,999),undefined);
  assert.equal(reusableMaster(null,stamp.owner,1001),undefined);
});

// Actual repository with a deterministic PostgREST-like test double, not a live service.
function mockRepo() {
  const calls: string[] = [];
  const data: Record<string, any[]> = {
    teachers: [{id:'t1',full_name:'Guru A'}], classes:[{id:'c1',display_name:'Kelas A'}],
    schedule_master:[{id:'s1',class_id:'c1',day_of_week:1,period:1,subject:'Math'}],
    schedule_master_teachers:[{schedule_id:'s1',position:1,teacher_id:'t1'}],
    schedule_incidentals:[], schedule_incidental_teacher_overrides:[], rooms:[], academic_events:[], coverage_slots:[],learning_tasks:[],task_resources:[],
  };
  let failedTable = '';
  const repo = new SupabaseScheduleRepository(() => ({ from(name: string) {
    const q = { select:()=>q, eq:()=>q, is:()=>q, neq:()=>q, order:()=>q,
      range:async (from:number,to:number) => { calls.push(name); return failedTable===name ? {data:null,error:{message:'offline'}} : {data:(data[name]??[]).slice(from,to+1),error:null}; } };
    return q;
  }} as unknown as ReturnType<NonNullable<ConstructorParameters<typeof SupabaseScheduleRepository>[0]>>));
  return { repo, calls, data, fail: (name:string)=>{failedTable=name;} };
}

test('actual repository reads 11 groups full; selective refresh reads 6 and applies fresh operational rows', async () => {
  const {repo,calls,data}=mockRepo();
  const first=await repo.loadState();
  assert.equal(calls.length,11);
  assert.equal(first.snapshot.schedules[0].guru1,'Guru A');
  calls.length=0;
  data.academic_events=[{id:'e1',date_start:'2026-12-03',date_end:'2026-12-03',event_name:'Ujian',event_type:'EVENT',scope:'ALL'}];
  const second=await repo.loadState(first.stableRows);
  assert.deepEqual(calls.sort(),['academic_events','coverage_slots','learning_tasks','schedule_incidental_teacher_overrides','schedule_incidentals','task_resources'].sort());
  assert.equal(second.stableRows.teachers,first.stableRows.teachers);
  assert.deepEqual(second.snapshot.schedules,first.snapshot.schedules);
  assert.equal(second.snapshot.kalenderAkademik[0].nama_kegiatan,'Ujian');
  calls.length=0;
  data.teachers=[{id:'t1',full_name:'Guru A Baru'}];
  const third=await repo.loadState();
  assert.equal(calls.length,11);
  assert.equal(third.snapshot.schedules[0].guru1,'Guru A Baru');
});

test('partial repository read failure propagates instead of silently returning stale data', async () => {
  const {repo,fail}=mockRepo();
  const first=await repo.loadState();
  fail('coverage_slots');
  await assert.rejects(repo.loadState(first.stableRows),/coverage_slots: offline/);
});

test('diagnostics preserve return values and errors', async () => {
  assert.equal(await measureRead('test',async()=>42),42);
  await assert.rejects(measureRead('test',async()=>{throw Error('offline')}),/offline/);
});

test('shell keeps lazy boundaries, forced manual read, authorization and full fallback', () => {
  const app=readFileSync('src/App.tsx','utf8');
  assert.match(app,/const ManagementAnalytics = lazy\(/);
  assert.match(app,/const TeacherIndividualStatistics = lazy\(/);
  assert.match(app,/<Suspense fallback=/);
  assert.match(app,/repository\.loadState\(reuse\)\.catch/);
  assert.match(app,/if \(!reuse\) throw error; return repository\.loadState\(\)/);
  assert.match(app,/staffMasterRef\.current = null/);
  assert.match(app,/requestId !== snapshotRequestRef\.current/);
  assert.match(app,/isAdmin \? refreshFromSupabase\(\) : refreshPublicSupabase\(true\)/);
  assert.match(app,/onRefreshSnapshot=\{async \(\) => \{ await refreshFromSupabase\(\); \}\}/);
  assert.match(app,/context\.roles\.some/);
});
