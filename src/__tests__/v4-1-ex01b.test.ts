import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {countExamDraft,isExamDataSummary,type ExamDraftData} from '../domain/examData';
import {en,ar} from '../i18n/translations';
const read=(p:string)=>readFileSync(p,'utf8');
const sql=read('supabase/migrations/202612040002_v4_1_ex01b_exam_data.sql');
const date='2026-12-04';
const data:ExamDraftData={sessions:[{exam_date:date,session_code:'HR',start_time:'07:15',end_time:'07:40'},{exam_date:date,session_code:'S1',start_time:'08:00',end_time:'10:00'}],rooms:[{room_code:'ROOM 1',physical_room_id:null},{room_code:'ROOM 2',physical_room_id:null}],room_classes:[{room_code:'ROOM 1',class_id:'A'},{room_code:'ROOM 1',class_id:'B'},{room_code:'ROOM 2',class_id:'A'}],slots:[{exam_date:date,session_code:'S1',room_code:'ROOM 1',teacher_id:'X'},{exam_date:date,session_code:'S1',room_code:'ROOM 2',teacher_id:null},{exam_date:date,session_code:'HR',room_code:'ROOM 1',teacher_id:'X'}],subjects:[{exam_date:date,session_code:'S1',room_code:'ROOM 1',class_id:'A',subject:'Math'},{exam_date:date,session_code:'S1',room_code:'ROOM 1',class_id:'B',subject:'Arabic'},{exam_date:date,session_code:'S1',room_code:'ROOM 2',class_id:'A',subject:'Math'}]};
test('one slot counts once across multiple participants; HR excluded from invigilation',()=>assert.deepEqual(countExamDraft(data),{sessions:2,rooms:2,exam_slots:2,assigned:1,waiting:1,subjects:3}));
test('empty and missing supervisor are distinct',()=>{assert.equal(countExamDraft({...data,slots:[]}).waiting,0);assert.equal(countExamDraft(data).waiting,1);});
test('summary rejects invalid/mismatched response instead of pretending zero',()=>{
  const s={...countExamDraft(data),event_id:'E',status:'DRAFT',updated_at:'2026-12-04T00:00:00Z'};
  // Validate independent response objects: event-specific negative checks must
  // not narrow the reusable fixture to never through assert.ok's assertion signature.
  assert.equal(isExamDataSummary({...s},'E'),true);
  assert.equal(isExamDataSummary({...s},'OTHER'),false);
  assert.equal(isExamDataSummary({...s,waiting:3},'E'),false);
  assert.equal(isExamDataSummary({...s,rooms:-1},'E'),false);
  assert.equal(isExamDataSummary(null,'E'),false);
});
test('database source contains event-scoped composite FKs, teacher uniqueness, optional room mapping',()=>{assert.match(sql,/primary key\(event_id,exam_date,session_code,room_code\)/);assert.match(sql,/foreign key\(event_id,room_code,class_id\)/);assert.match(sql,/unique index ex01b_teacher_once_per_session.*where teacher_id is not null/);assert.match(sql,/physical_room_id text references public.rooms\(id\)/);});
test('source locks one draft, checks version, never writes regular data',()=>{assert.match(sql,/where id=p_event_id for update/);assert.match(sql,/e.status<>'DRAFT' or e.updated_at is distinct from p_expected_updated_at/);assert.match(sql,/delete from public.ejadwal_exam_slots where event_id=p_event_id/);assert.match(sql,/greatest\(clock_timestamp\(\),e.updated_at\+interval '1 microsecond'\)/);assert.doesNotMatch(sql,/(?:insert into|update|delete from) public\.(teachers|classes|rooms|schedule_master|leave_requests)\b/i);});
test('source guards date bounds, overlap, nonempty exam subjects and split class consistency',()=>{assert.match(sql,/ex01b_guard_event_dates/);assert.match(sql,/s.exam_date not between e.date_start and e.date_end/);assert.match(sql,/a.start_time<b.end_time and b.start_time<a.end_time/);assert.match(sql,/Exam slot has no class\/subject/);assert.match(sql,/group by exam_date,session_code,class_id having count\(distinct lower\(btrim\(subject\)\)\)>1/);});
test('source enables RLS and closes direct access, both RPCs staff guarded',()=>{assert.match(sql,/enable row level security/);assert.match(sql,/revoke all on public.%I from public, anon, authenticated/);assert.equal((sql.match(/not coalesce\(public.current_user_is_staff\(\),false\)/g)||[]).length,2);assert.match(sql,/revoke all on function public.ejadwal_replace_exam_draft_data_v1.*from public, anon, authenticated/);});
test('summary UI is scoped to import page, no startup hook or upload wiring',()=>{assert.match(read('src/components/ExamFoundationAdmin.tsx'),/page==='exam-import'&&<ExamDataReadiness\/>/);assert.doesNotMatch(read('src/App.tsx'),/ExamDataRepository|ejadwal_exam_draft_summary_v1/);assert.doesNotMatch(read('src/components/ExamDataReadiness.tsx'),/replaceDraft\(/);for(const k of ['Ringkasan data ujian','Sesi terdaftar','Ruang terdaftar','Slot ujian','Pengawas terisi','Pengawas belum ditentukan','Pasangan kelas dan mapel']){assert.ok(en[k]);assert.ok(ar[k]);}});
test('rollback refuses data and preserves event table',()=>{const r=read('SQL_ROLLBACK_V4_1_EX01B.sql');assert.match(r,/rollback refused/);assert.doesNotMatch(r,/drop table public.ejadwal_exam_events/);});
