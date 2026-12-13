import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {TeacherOperationalStatisticsV319Repository} from '../infrastructure/repositories/teacherOperationalStatisticsV319Repository';
import {loadPermissionPatternStatistics} from '../infrastructure/repositories/permissionPatternStatisticsRepository';
import {requireSupabaseClient} from '../infrastructure/supabase/client';
const start='2026-11-01',end='2026-11-30',teacher='t1';
const metric={teacher_id:teacher,effective_teaching_jp:12,leave_jp:2,effective_teaching_days:5,leave_days:1};
const event={teacher_id:teacher,late_total:2,late_personal:1,late_duty:1,late_other:0,early_total:1,early_personal:0,early_duty:1,early_other:0,review_days:0};
type Reply={data:unknown,error:null|{code:string,message:string}};
const ok=(data:unknown):Reply=>({data,error:null});
const fail=(code:string):Reply=>({data:null,error:{code,message:code}});
function mock(...replies:Reply[]) {
 const calls:{name:string,args:unknown}[]=[];
 const getClient=()=>({rpc:async(name:string,args:unknown)=>{calls.push({name,args});const reply=replies.shift();if(!reply)throw new Error('unexpected RPC');return reply;}} as unknown as ReturnType<typeof requireSupabaseClient>);
 return {getClient,calls,repo:new TeacherOperationalStatisticsV319Repository(getClient)};
}
test('individual JP uses one scoped request with teacher filter',async()=>{
 const m=mock(ok([metric])); const v=await m.repo.load(teacher,start,end);
 assert.equal(v.effectiveTeachingJp,12);
 assert.deepEqual(m.calls,[{name:'ejadwal_teacher_effective_activity_v318_hf114',args:{p_date_start:start,p_date_end:end,p_teacher_id:teacher}}]);
});
test('legacy effective endpoint fallback only when missing',async()=>{
 const m=mock(fail('PGRST202'),ok([metric,{...metric,teacher_id:'t2'}]));
 assert.equal((await m.repo.load(teacher,start,end)).leaveJp,2);assert.equal(m.calls[1].name,'ejadwal_teacher_effective_activity_v318');
 assert.deepEqual(m.calls[1].args,{p_date_start:start,p_date_end:end});
 for(const code of ['42501','57014','42883']){const n=mock(fail(code));await assert.rejects(n.repo.load(teacher,start,end),new RegExp(code));assert.equal(n.calls.length,1);}
});
test('missing or duplicate teacher result not interpreted as zero',async()=>{
 for(const rows of [[],[metric,metric]]){const m=mock(ok(rows));await assert.rejects(m.repo.load(teacher,start,end));assert.equal(m.calls.length,1);}
 const m=mock();await assert.rejects(m.repo.load('',start,end));assert.equal(m.calls.length,0);
});
test('permission v2 preserves scoped and global breakdown; no duplicate counting',async()=>{
 for(const id of [teacher,null]){const m=mock(ok({rows:[event]}));const result=await loadPermissionPatternStatistics(start,end,id,m.getClient);
 assert.equal(result.rows?.t1.late.total,2);assert.equal(result.rows?.t1.late.duty,1);assert.deepEqual(m.calls,[{name:'ejadwal_permission_pattern_statistics_v2',args:{p_date_start:start,p_date_end:end,p_teacher_id:id}}]);}
});
test('permission fallback only for missing RPC, other errors and malformed data remain unavailable',async()=>{
 const m=mock(fail('PGRST202'),ok({rows:[event]}));assert.equal((await loadPermissionPatternStatistics(start,end,teacher,m.getClient)).rows?.t1.early.total,1);assert.equal(m.calls[1].name,'ejadwal_permission_pattern_statistics_v1');
 for(const r of [fail('42501'),fail('57014'),ok({rows:[{...event,late_total:999}]})]){const n=mock(r);assert.equal((await loadPermissionPatternStatistics(start,end,teacher,n.getClient)).rows,null);assert.equal(n.calls.length,1);}
});
const sql=readFileSync('supabase/migrations/202612030005_v3_20_hf11_4_analytics_optimization.sql','utf8');
test('SQL set aggregation preserves zero rows and inactive teacher inclusion',()=>{
 assert.match(sql,/FROM teaching_units GROUP BY teacher_id/);assert.match(sql,/FROM leave_jp GROUP BY teacher_id/);assert.match(sql,/FROM leave_days GROUP BY teacher_id/);
 assert.match(sql,/t\.is_active OR tc\.teacher_id IS NOT NULL OR ld\.teacher_id IS NOT NULL/);assert.match(sql,/coalesce\(tc\.jp,0\)/);
 assert.equal((sql.split('teacher_counts AS')[0].match(/p_teacher_id IS NULL/g)||[]).length,7);
 assert.match(sql,/DISTINCT candidate\.teacher_id,candidate\.schedule_date,candidate\.period/);
});
test('SQL permission scope precedes aggregation and legacy endpoints untouched',()=>{
 assert.match(sql,/AND \(p_teacher_id IS NULL OR lr\.teacher_id = p_teacher_id\)[\s\S]*?per_period AS/);
 assert.match(sql,/chunk\.n \* 31 \+ 30\), p_teacher_id/);
 assert.match(sql,/classification_status = 'OK' AND e\.active IS TRUE/);
 assert.equal((sql.match(/current_user_is_staff\(\) IS NOT TRUE/g)||[]).length,2);
 assert.match(sql,/REVOKE ALL ON FUNCTION public\.ejadwal_teacher_daily_permission_patterns_hf114_internal\(date,date,uuid\) FROM PUBLIC, anon, authenticated, service_role/);
 assert.doesNotMatch(sql,/GRANT EXECUTE ON FUNCTION public\.ejadwal_teacher_daily_permission_patterns_hf114_internal/);
 assert.doesNotMatch(sql,/CREATE OR REPLACE FUNCTION public\.ejadwal_teacher_daily_permission_patterns_v1\(/);
 assert.doesNotMatch(sql,/CREATE (TABLE|INDEX|TRIGGER|MATERIALIZED VIEW)/i);
});
test('management category read starts in parallel and stale responses are guarded',()=>{
 const ui=readFileSync('src/components/ManagementAnalytics.tsx','utf8');
 assert.match(ui,/const \[next, categories\] = await Promise\.all\(\[\s*new ManagementAnalyticsRepository\(\)\.load\(startDate, endDate\),\s*new LeaveCategorySummaryV320Repository\(\)\.load\(startDate,endDate\)/);
 assert.match(ui,/if \(request !== analyticsRequest\.current\) return;/);assert.match(ui,/return \(\) => \{ \+\+analyticsRequest\.current; \}/);
});
