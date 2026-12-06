import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {leaveDayDisplayBuckets,makeLeaveDayReport,leaveDayCsv,parseLeaveDayEvents} from '../domain/leaveDaysAnalyticsV320';
import {parsePreviewPage,previewMode,previewPage,previewUrl,PREVIEW_WIDTHS} from '../domain/mobilePreview';
import {en,ar} from '../i18n/translations';
const read=(p:string)=>readFileSync(p,'utf8');
const days=(dates:string[],category='PERSONAL')=>parseLeaveDayEvents(dates.map((date,i)=>({date,teacher_id:`t${i}`,teacher_name:`Teacher ${i}`,category})));

test('daily display excludes weekend dates but preserves real zero weekdays',()=>{
 const report=makeLeaveDayReport(days(['2026-11-09','2026-11-13','2026-11-16']),'2026-11-09','2026-11-17','weekly','ALL');
 const visible=leaveDayDisplayBuckets(report.buckets,'weekly');
 assert.deepEqual(visible.map(x=>x.key),['2026-11-09','2026-11-10','2026-11-11','2026-11-12','2026-11-13','2026-11-16','2026-11-17']);
 assert.deepEqual(visible.map(x=>x.teacherDays),[1,0,0,0,1,1,0]);
 assert.equal(report.buckets.length,9);
});
test('weekend duty data remains in totals, ranking and full CSV; show-weekend restores daily buckets',()=>{
 const report=makeLeaveDayReport(days(['2026-11-13','2026-11-14','2026-11-15'],'SCHOOL_DUTY'),'2026-11-13','2026-11-16','weekly','ALL');
 assert.equal(report.totalDays,3); assert.equal(report.teacherRanking.length,3);
 assert.deepEqual(leaveDayDisplayBuckets(report.buckets,'weekly').map(x=>x.teacherDays),[1,0]);
 assert.strictEqual(leaveDayDisplayBuckets(report.buckets,'weekly',true),report.buckets);
 const csv=leaveDayCsv(report,'2026-11-13','2026-11-16','weekly','ALL');
 assert.match(csv,/2026-11-14/);assert.match(csv,/2026-11-15/);
});
test('weekend-only date window has no visible bars; cross-year weekday handling is UTC date safe',()=>{
 const report=makeLeaveDayReport([],'2026-11-14','2026-11-15','weekly','ALL');
 assert.deepEqual(leaveDayDisplayBuckets(report.buckets,'weekly'),[]);
 const across=makeLeaveDayReport([],'2026-12-31','2027-01-04','weekly','ALL');
 assert.deepEqual(leaveDayDisplayBuckets(across.buckets,'weekly').map(x=>x.key),['2026-12-31','2027-01-01','2027-01-04']);
});
test('monthly, semester and yearly aggregates and category filters keep prior meaning',()=>{
 for(const mode of ['monthly','semester','yearly'] as const){
  const report=makeLeaveDayReport(days(['2026-11-14','2026-11-16']),'2026-11-01','2026-11-30',mode,'PERSONAL');
  assert.strictEqual(leaveDayDisplayBuckets(report.buckets,mode),report.buckets);assert.equal(report.totalDays,2);
 }
 const report=makeLeaveDayReport(days(['2026-11-14'],'PERSONAL'),'2026-11-13','2026-11-16','weekly','SCHOOL_DUTY');
 assert.equal(report.totalDays,0);assert.deepEqual(leaveDayDisplayBuckets(report.buckets,'weekly').map(x=>x.teacherDays),[0,0]);
});
test('preview URLs preserve only allowlisted navigation, never credentials or special smoke/write modes',()=>{
 const url='https://school.example/admin?role=admin&supabase-inval-write=1&token=secret#access_token=secret';
 const mobile=previewUrl(url,'mobile','management-analytics');
 assert.equal(mobile,'https://school.example/admin?neo-view=mobile&neo-page=management-analytics');
 const frame=previewUrl(mobile,'frame','management-analytics');
 assert.equal(frame,'https://school.example/admin?neo-view=frame&neo-page=management-analytics');
 assert.equal(previewUrl(frame,'desktop','jadwal-kelas'),'https://school.example/admin?neo-page=jadwal-kelas');
 assert.equal(previewPage('?neo-page=approval-izin'),'approval-izin');
 assert.equal(previewPage('?neo-page=unknown'),'dashboard');
 assert.equal(parsePreviewPage({page:'dashboard'}),'dashboard');
 assert.deepEqual(PREVIEW_WIDTHS,[360,390,430]);
});
test('preview route only creates wrapper top-level; child cannot create recursive iframe',()=>{
 assert.equal(previewMode('?neo-view=mobile',false),'mobile');
 assert.equal(previewMode('?neo-view=mobile',true),'desktop');
 assert.equal(previewMode('?neo-view=frame',true),'frame');
 assert.equal(previewMode('?neo-view=frame',false),'desktop');
 assert.equal(previewMode('',false),'desktop');
});
test('wrapper does not import App or database; message source, origin, page and stable iframe are guarded',()=>{
 const main=read('src/main.tsx'), ui=read('src/components/ui/MobilePreview.tsx'), app=read('src/App.tsx');
 assert.doesNotMatch(main,/import App from/);assert.match(main,/if \(previewMode[\s\S]*?import\("\.\/components\/ui\/MobilePreview"\)/);
 assert.match(main,/else \{[\s\S]*?import\("\.\/App.tsx"\)/);
 assert.doesNotMatch(ui,/import.*(?:App|supabase)|\.rpc\(|fetch\(/i);
 assert.match(ui,/event.origin !== window.location.origin \|\| event.source !== frame.current\?\.contentWindow/);
 assert.match(ui,/parsePreviewPage\(event.data.page\)/);assert.match(ui,/const \[src\] = useState/);assert.match(ui,/<iframe[^>]*src=\{src\}[^>]*style=\{\{width\}\}/);
 assert.match(app,/window.parent.postMessage\(\{ type: PREVIEW_MESSAGE, action: "page", page: activePage \}, window.location.origin\)/);
 assert.match(app,/onClick=\{switchViewport\}/);assert.match(app,/window.confirm\(t\(PREVIEW_RELOAD_WARNING\)\)/);assert.match(ui,/window.confirm\(t\(PREVIEW_RELOAD_WARNING\)\)/);
 assert.match(app,/activePage === "management-analytics"[\s\S]*?isAdmin \? \(/);
 assert.match(app,/localStorage.getItem\("selectedTeacher"\)/);
});
test('visible chart and period table share the same filtered buckets; export and ratios remain based on full report',()=>{
 const s=read('src/components/ManagementLeaveDaysAnalytics.tsx');
 assert.match(s,/useState\(false\)/);assert.match(s,/displayBuckets.map\(bucket=><div/);assert.match(s,/displayBuckets.map\(bucket=><tr/);
 assert.match(s,/Math.max\(1,\.\.\.displayBuckets.map/);assert.match(s,/leaveDayCsv\(report,/);assert.match(s,/teacherDayLeaveRate\(report.totalDays,expectedDays\)/);
 assert.match(s,/hiddenWeekendDays>0/);assert.match(s,/displayBuckets.length===0/);assert.match(s,/Tampilkan Sabtu–Minggu/);
});
test('new preview and chart UI labels have English and Arabic translations',()=>{
 for(const k of ['Pratinjau Mobile','Kembali ke Desktop','Lebar layar','Lebar viewport aktual','Data langsung · bukan lingkungan simulasi','Tampilkan Sabtu–Minggu','Senin–Jumat','Tidak ada hari Senin–Jumat dalam rentang ini.']){assert.ok(en[k],k);assert.ok(ar[k],k);}
});
