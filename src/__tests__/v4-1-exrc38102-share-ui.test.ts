import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {activeBroadcasts,type ScheduleBroadcast} from '../domain/schedule/scheduleBroadcast';
const page=readFileSync('src/components/JadwalKelas.tsx','utf8');
const panel=readFileSync('src/components/ScheduleBroadcastPanel.tsx','utf8');
const simple=panel.slice(panel.indexOf(' if(simple){'),panel.indexOf(' return <section className="mt-3'));
test('staff parent controls start closed and reset on class or role change',()=>{
 assert.match(page,/\[parentExportOpen,setParentExportOpen\] = useState\(false\)/);
 assert.match(page,/setParentExportOpen\(false\);setParentExportDate\("all"\);\},\[selectedClass,isAdmin\]/);
 assert.match(page,/isAdmin && parentExportOpen && <div id="parent-export-options"/);
 assert.match(page,/aria-expanded=\{parentExportOpen\}/);
});
test('public users see simple share and use whole selected effective week',()=>{
 assert.match(page,/const parentDate = isAdmin && parentDates.some/);
 assert.match(page,/!isAdmin && \(days.length>0\?<ScheduleBroadcastShare[^\n]*simple=\{true\}/);
 assert.match(page,/week:classWeekMap/);
});
test('simple branch renders exactly one button, with disabled empty/loading state',()=>{
 assert.equal((simple.match(/<button\b/g)||[]).length,1);
 assert.match(simple,/Share BC ke Orang Tua/);assert.match(simple,/BC tidak tersedia/);
 assert.match(simple,/disabled=\{!ready\|\|!chosen\|\|sharing\|\|\(!file&&!imageError\)\}/);
 assert.doesNotMatch(simple,/<textarea|<select|Muat ulang BC|Salin BC|Unduh PNG/);
});
test('public multiple BC resolves newest eligible without admin selection',()=>{
 const b:ScheduleBroadcast={id:'a',body:'A',expires_on:'2026-12-15',enabled:true,updated_at:'2026-12-13T01:00:00Z'};
 const rows=[b,{...b,id:'b',updated_at:'2026-12-13T02:00:00Z'},{...b,id:'c',enabled:false,updated_at:'2026-12-13T03:00:00Z'}];
 assert.equal(activeBroadcasts(rows,new Date('2026-12-13T03:00:00Z'))[0].id,'b');
 assert.match(panel,/const chosen=simple\?active\[0\]:/);
});
test('one-click share uses native media or encoded WA text and same image download',()=>{
 const handler=panel.slice(panel.indexOf(' const shareSimple='),panel.indexOf(' if(simple){'));
 assert.match(handler,/if\(sharing\)return/);assert.match(handler,/if\(!validNow\(\)\)\{setRows/);
 assert.match(handler,/if\(supported&&failedNativeKey!==key\)\{share\(\);return;\}/);
 assert.match(handler,/downloadParentPngFile\(file\)/);
 assert.match(handler,/https:\/\/wa\.me\/\?text=\$\{encodeURIComponent\(caption\)\}/);
 assert.match(handler,/noopener noreferrer/);
 assert.doesNotMatch(handler,/await /);
});
test('legacy class PNG controls and generator restricted to staff UI',()=>{
 assert.match(page,/isAdmin&&<div className="flex justify-end"><button[^\n]*onClick=\{handleDownloadImage\}/);
 assert.match(page,/isAdmin && <div className="flex justify-end gap-3 flex-wrap">\s*<button\s*id="download-timetable-png-btn"/);
 assert.match(page,/isAdmin&&<ScheduleBroadcastGenerator/);
});
