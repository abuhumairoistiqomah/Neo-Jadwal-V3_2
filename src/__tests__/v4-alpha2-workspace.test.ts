import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { managementWorkspaceSummary, summarizeTeacherWorkspace, pickWorkspaceLesson, schoolClockMinutes, type WorkspaceLesson } from '../domain/schedule/workspaceOverview';
import { en, ar } from '../i18n/translations';
import type { LogIzinItem, Teacher } from '../domain/models';
const day='2026-12-03';
const log=(id:string,status:string,extra:Partial<LogIzinItem>={}):LogIzinItem=>({id,tanggal:day,guru_izin:'A',alasan:'',jam_ke:1,kelas:'K1',mapel:'Math',guru_pengganti:'',coverage_status:status,...extra});
const row=(id:string,jp:number,extra:Partial<WorkspaceLesson>={}):WorkspaceLesson=>({id,jam_ke:jp,mapel:'Math',kelas:'K1',isInval:false,isCancelledForInval:false,isCancelledForKalender:false,teacherUnavailable:{unavailable:false},dutyConflict:false,isConflict:false,kelasgabung:'Tidak',...extra});

test('management counts persisted today coverage rows, not persons or requests; other status stays separate',()=>{
  const logs=[log('1','ASSIGNED',{guru_pengganti:'B'}),log('2','COMPLETED',{guru_pengganti:'B'}),log('3','WAITING'),log('4','NO_SUBSTITUTE'),log('5','ASSIGNED'),log('6',''),log('7','CANCELLED'),log('8','EXPIRED'),log('9','WAITING',{tanggal:'2026-12-04'}),log('10','WAITING',{tanggal:'2026-12-02'})];
  const result=managementWorkspaceSummary([{nama:'A'} as Teacher,{nama:'Guru belum ditentukan'} as Teacher],logs,day);
  assert.equal(result.directoryCount,2);assert.equal(result.coverageCount,6);assert.equal(result.assignedCount,2);assert.equal(result.waitingCount,1);assert.equal(result.otherCount,3);assert.deepEqual(result.waitingRows.map(x=>x.id),['3']);
});
test('management task count follows Action Center grouping, date and completion rules',()=>{
  const logs=[log('1','ASSIGNED',{guru_pengganti:'B'}),log('2','ASSIGNED',{guru_pengganti:'B',kelas:'K2'}),log('3','ASSIGNED',{guru_pengganti:'B',tanggal:'2026-12-04'}),log('4','ASSIGNED',{guru_pengganti:'B',tanggal:'2026-12-02'}),log('5','ASSIGNED',{guru_pengganti:'B',jam_ke:2,tugas:'done'}),log('6','WAITING'),log('7','CANCELLED',{guru_pengganti:'C'})];
  const result=managementWorkspaceSummary([],logs,day);
  assert.equal(result.missingTasks.length,2);assert.equal(result.missingToday,1);assert.equal(result.missingTasks[0].classLabel,'K1 + K2');
});
test('teacher counts distinct JP including JP0, excludes cancelled/absent rows and preserves warning count',()=>{
  const rows=[row('0',0),row('1',1),row('1b',1,{kelas:'K2'}),row('2',2,{isInval:true}),row('3',3,{isCancelledForKalender:true}),row('4',4,{teacherUnavailable:{unavailable:true}}),row('5',5,{isCancelledForInval:true}),row('6',6,{dutyConflict:true}),row('bad',7)];
  const result=summarizeTeacherWorkspace(rows);assert.equal(result.regular,3);assert.equal(result.badal,1);assert.equal(result.attention,4);assert.deepEqual(result.active.map(x=>x.id),['0','1','1b','2','6']);
});
test('combined sessions do not create false conflict alerts',()=>{
  assert.equal(summarizeTeacherWorkspace([row('1',1,{isConflict:true,kelasgabung:'Iya'}),row('2',2,{isConflict:true,kelasgabung:'Bergantian'})]).attention,0);
  assert.equal(summarizeTeacherWorkspace([row('1',1,{isConflict:true})]).attention,1);
});
test('teacher preview switches current / next / finished on Jakarta clock boundaries',()=>{
  const rows=[row('a',1,{clock:'07:40 - 08:40'}),row('b',2,{clock:'08:45 - 09:40'})];
  assert.equal(pickWorkspaceLesson(rows,day,day,459).kind,'next');
  assert.equal(pickWorkspaceLesson(rows,day,day,460).kind,'current');
  assert.equal(pickWorkspaceLesson(rows,day,day,520).kind,'next');
  assert.equal(pickWorkspaceLesson(rows,day,day,580).kind,'done');
  assert.equal(schoolClockMinutes(new Date('2026-12-03T00:40:00Z')),460);
});
test('non-today, unknown or conflicting time falls back to earliest period instead of live claim',()=>{
  const timed=row('a',1,{clock:'07:40 - 08:40'});
  for(const rows of [[timed,row('b',2)],[timed,row('b',2,{clock:'99:00 - 09:40'})],[timed,row('b',2,{clock:'08:40 - 09:40',dutyConflict:true})]]) assert.equal(pickWorkspaceLesson(rows,day,day,490).kind,'first');
  assert.equal(pickWorkspaceLesson([timed],'2026-12-04',day,490).kind,'first');assert.equal(pickWorkspaceLesson([],day,day,490).kind,'empty');
});
test('all simultaneous current or next cards remain visible',()=>{
  const rows=[row('a',1,{clock:'07:40 - 08:40'}),row('b',1,{clock:'07:40 - 08:30',kelas:'K2'})];
  for(const min of [450,460]) assert.equal(pickWorkspaceLesson(rows,day,day,min).rows.length,2);
});
test('workspace route remains behind loaded snapshot and staff-only branch, no new writes or reads',()=>{
  const app=readFileSync('src/App.tsx','utf8');const ui=readFileSync('src/components/WorkspaceOverview.tsx','utf8');const dashboard=readFileSync('src/components/Dashboard.tsx','utf8');
  assert.match(app,/!snapshotLoading && !snapshotError && \(<Suspense/);
  assert.match(app,/activePage === "dashboard" && isAdmin && staffWorkspace === "management"[\s\S]*?<ManagementWorkspace/);
  assert.match(app,/activePage === "dashboard" && \(!isAdmin \|\| staffWorkspace === "teacher"\)[\s\S]*?<Dashboard/);
  assert.doesNotMatch(ui,/supabase|fetch\(|\.rpc\(|localStorage/i);assert.match(dashboard,/return mergedAllSchedules\.map/);assert.match(dashboard,/resolveDashboardClassTime\(/);assert.match(dashboard,/<TeacherDayOverview/);
});
test('new workspace dictionary labels have English and Arabic counterparts',()=>{
  const ui=readFileSync('src/components/WorkspaceOverview.tsx','utf8');
  const keys=[...ui.matchAll(/(?:label|hint|description)="([^"]+)"|<T>\{'([^']+)'\}<\/T>|\bt\('([^']+)'\)/g)].map(m=>m[1]||m[2]||m[3]);
  for(const key of keys){assert.ok(en[key],`English: ${key}`);assert.ok(ar[key],`Arabic: ${key}`);}
  assert.deepEqual(Object.keys(en).sort(),Object.keys(ar).sort());
});
