import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {getSchoolTodayISO} from '../domain/date';
import {CALENDAR_NOTICE_KEY, millisecondsUntilSchoolMidnight, noticeIsOpen, readNoticeDate, writeNoticeDate, type NoticeStorage} from '../domain/dailyCalendarNotice';
import {en,ar} from '../i18n/translations';
const read=(path:string)=>readFileSync(path,'utf8');
const component=(name:string)=>read(`src/components/${name}.tsx`);
function mockStorage():NoticeStorage {
 const values=new Map<string,string>();
 return {getItem:k=>values.get(k)??null,setItem:(k,v)=>{values.set(k,v);},removeItem:k=>{values.delete(k);}};
}
test('calendar notice starts open, same-day hide persists on remount and manual reopen clears preference',()=>{
 const storage=mockStorage(), date='2026-12-03';
 assert.equal(noticeIsOpen(readNoticeDate(storage),date),true);
 writeNoticeDate(storage,date);assert.equal(storage.getItem(CALENDAR_NOTICE_KEY),date);
 assert.equal(noticeIsOpen(readNoticeDate(storage),date),false);
 assert.equal(noticeIsOpen(readNoticeDate(storage),'2026-12-04'),true);
 writeNoticeDate(storage,null);assert.equal(readNoticeDate(storage),null);
 assert.equal(noticeIsOpen(readNoticeDate(storage),date),true);
});
test('school midnight uses WIB, not device timezone or 24h since clicking',()=>{
 const before=new Date('2026-12-03T16:59:59.500Z'), after=new Date('2026-12-03T17:00:00.000Z');
 assert.equal(getSchoolTodayISO(before),'2026-12-03');assert.equal(getSchoolTodayISO(after),'2026-12-04');
 assert.equal(millisecondsUntilSchoolMidnight(before),500);
 assert.equal(millisecondsUntilSchoolMidnight(after),86_400_000);
 assert.equal(noticeIsOpen('2026-12-03',getSchoolTodayISO(after)),true);
 assert.equal(millisecondsUntilSchoolMidnight(new Date('2026-12-31T16:59:59Z')),1000);
});
test('missing or blocked storage cannot crash dashboard preference',()=>{
 const denied=()=>{throw Error('storage blocked');}; const storage={getItem:denied,setItem:denied,removeItem:denied};
 assert.equal(readNoticeDate(storage),null);assert.doesNotThrow(()=>writeNoticeDate(storage,'2026-12-03'));assert.doesNotThrow(()=>writeNoticeDate(storage,null));
 assert.equal(readNoticeDate(undefined),null);assert.doesNotThrow(()=>writeNoticeDate(undefined,'2026-12-03'));
});
test('calendar hook checks date at midnight, on resume and across tabs, with cleanup and no network',()=>{
 const hook=read('src/hooks/useDailyCalendarNotice.ts'); const dashboard=component('Dashboard');
 assert.match(hook,/setTimeout\(syncClock, millisecondsUntilSchoolMidnight/);assert.match(hook,/addEventListener\('visibilitychange', syncClock\)/);assert.match(hook,/addEventListener\('storage', syncStorage\)/);assert.match(hook,/removeEventListener\('storage', syncStorage\)/);assert.match(hook,/clearTimeout\(timer\)/);assert.doesNotMatch(hook,/fetch\(|\.rpc\(|setInterval/);
 assert.match(dashboard,/useDailyCalendarNotice\(\)/);assert.match(dashboard,/onClick=\{toggleCalendarDetails\}/);assert.match(dashboard,/aria-expanded=\{showCalendarDetails\}/);assert.match(dashboard,/<EducationReminder/);assert.match(component('EducationReminder'),/useState\(false\)/);
});
test('Badal progress is operator session count; existing submit guard and recommendation remain',()=>{
 const ui=component('InputGuruPengganti');assert.match(ui,/neo-op-steps/);assert.match(ui,/generatedRows.filter\(row => Boolean\(row.selectedPengganti\)\).length/);assert.match(ui,/max=\{generatedRows.length\}/);assert.match(ui,/onSubmit=\{handleSubmit\}/);assert.match(ui,/disabled=\{readOnlyPreview \|\| isSubmitting \|\| !approvedPeriodsReady\}/);assert.match(ui,/generatedRows.some\(row => !row.selectedPengganti\)/);
});
test('approval navigation is staff-only and preserves both queues and error state',()=>{
 const ui=component('LeaveApprovalAdmin');assert.match(ui,/\{isStaff && \(\s*<>\s*<nav className="neo-op-queue-nav"/);assert.match(ui,/id="neo-pending-approval"/);assert.match(ui,/id="neo-waiting-badal"/);assert.match(ui,/loading \|\| error \? "—" : requests.length/);assert.match(ui,/loading \|\| error \? "—" : waitingSessions.length/);assert.match(ui,/error && requests.length === 0/);assert.match(ui,/error && waitingSessions.length === 0/);assert.match(ui,/requests.map\(\(request\)/);assert.match(ui,/waitingSessions.map\(\(session\)/);
});
test('operational presentation is scoped; new labels translated',()=>{
 for(const n of ['InputGuruPengganti','LeaveApprovalAdmin','LeaveRequestForm','LateTaskCompletion','OperationalActionCenter','LogGuruPengganti','ApprovedLeaveMaintenanceAdmin'])assert.match(component(n),/neo-operations/);
 for(const k of ['Data izin','Pilih guru Badal','Simpan penugasan','Pilihan pengganti','sesi','Periode izin dan tugas','Antrean Persetujuan','Waiting List Badal','Antrean belum terverifikasi. Periksa pesan error dan muat ulang.','Memuat antrean...','Jumlah pilihan, bukan konfirmasi validasi atau penyimpanan.','Disembunyikan sampai pergantian hari WIB. Detail bisa dibuka kembali kapan saja.']){assert.ok(en[k],k);assert.ok(ar[k],k);}
 assert.match(read('src/index.css'),/\.neo-op-queue-nav/);
});
test('action center never reports unknown remote queues as zero while retaining snapshot-derived counts',()=>{
 const ui=component('OperationalActionCenter');assert.match(ui,/const queueUnknown = loading \|\| Boolean\(error\) \|\| !lastUpdatedAt/);assert.match(ui,/queueUnknown \? "—" : summary.totalActionCount/);assert.match(ui,/queueUnknown \? "—" : summary.pendingApprovalCount/);assert.match(ui,/queueUnknown && topPending.length === 0/);assert.match(ui,/queueUnknown && topWaiting.length === 0/);assert.match(ui,/\{summary.missingTaskCount\}/);assert.match(ui,/\{summary.conflictCount\}/);
});
