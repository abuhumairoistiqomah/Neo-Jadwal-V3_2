import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync,existsSync} from 'node:fs';
import {examDraftValid,validExamDate,isPublishedExamDate,type ExamEvent} from '../domain/examFoundation';
import {parsePreviewPage} from '../domain/mobilePreview';
import {en,ar} from '../i18n/translations';
const read=(p:string)=>readFileSync(p,'utf8');
const draft={title:'ASAS',date_start:'2026-12-04',date_end:'2026-12-08'};
test('draft dates validated incl leap days, reversed ranges, names',()=>{
 assert.equal(validExamDate('2024-02-29'),true);assert.equal(validExamDate('2026-02-29'),false);assert.equal(validExamDate('0000-01-01'),false);assert.equal(examDraftValid(draft),true);assert.equal(examDraftValid({...draft,title:' '}),false);assert.equal(examDraftValid({...draft,date_end:'2026-12-03'}),false);assert.equal(examDraftValid({...draft,id:'x'}),false);
});
test('future context rule only activates published event inclusive range',()=>{
 const event:ExamEvent={...draft,id:'x',updated_at:'2026-12-01T00:00:00Z',status:'DRAFT'};assert.equal(isPublishedExamDate(event,'2026-12-04'),false);const pub={...event,status:'PUBLISHED' as const};assert.equal(isPublishedExamDate(pub,'2026-12-04'),true);assert.equal(isPublishedExamDate(pub,'2026-12-08'),true);assert.equal(isPublishedExamDate(pub,'2026-12-09'),false);
});
test('admin group last, route guarded, preview supports new pages',()=>{
 const app=read('src/App.tsx');const nav=app.split('const navItems = [')[1].split('\n  ];')[0];assert.match(nav,/section: "Ujian"/);assert.match(nav,/id: "exam-periods"[^\n]*adminOnly: true/);assert.match(nav,/id: "exam-import"[^\n]*adminOnly: true/);assert.ok(nav.lastIndexOf('exam-import')>nav.lastIndexOf('schedule-syaikh-import'));assert.match(app,/activePage === "exam-import"\) && \(isAdmin/);assert.equal(parsePreviewPage('exam-periods'),'exam-periods');assert.equal(parsePreviewPage('exam-import'),'exam-import');
});
test('calendar tab lazy and staff gated; published context resolver isolated',()=>{
 const ui=read('src/components/OperationalCalendarV319Admin.tsx');assert.match(ui,/tab==='EXAM'&&canManage/);assert.match(ui,/lazy\(\(\)=>import\('\.\/ExamFoundationAdmin'\)/);assert.doesNotMatch(read('src/App.tsx'),/isPublishedExamDate|ExamFoundationRepository/);assert.match(read('src/App.tsx'),/initialExamMode/);
});
test('SQL draft RPC guarded, no direct writes and no overwrite after concurrent edit',()=>{
 const sql=read('supabase/migrations/202612040001_v4_1_ex01a_exam_foundation.sql');assert.match(sql,/enable row level security/);assert.match(sql,/not public.current_user_is_staff\(\)/);assert.match(sql,/status='DRAFT' and updated_at=p_expected_updated_at/);assert.match(sql,/revoke all on public.ejadwal_exam_events from public, anon, authenticated/);assert.doesNotMatch(sql,/grant (insert|update|delete)/i);
});
test('template exists, obsolete upcoming modules removed, translations present',()=>{
 assert.ok(existsSync('public/templates/exam-import-v0.1.xlsx'));assert.doesNotMatch(read('src/components/ExamFoundationAdmin.tsx'),/Modul ujian berikutnya/);for(const k of ['Ujian','Periode Ujian','Import Jadwal Ujian','Simpan draft','Unduh Template Excel','Belum aktif']){assert.ok(en[k]);assert.ok(ar[k]);}
});
