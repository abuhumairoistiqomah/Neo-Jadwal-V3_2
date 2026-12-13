import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {compactParentRows,parentExportLayout,parentRasterScale,renderParentScheduleHtml,type ParentRow,type ParentSchedule} from '../domain/schedule/parentScheduleExport';
const lesson:ParentRow={start:'07:40',end:'08:40',title:'Math',teachers:['A','B'],room:'LAB',kind:'lesson',detail:'Pengayaan'};
const next={...lesson,start:'08:40',end:'09:40'};
const sample=(n:number):ParentSchedule=>({className:'REMEDIAL SD DAY 1 IKHWAN',temporary:true,days:Array.from({length:n},(_,i)=>({name:['Senin','Selasa','Rabu','Kamis','Jumat','Sabtu'][i],date:`2026-12-${14+i}`,rows:[lesson,next]}))});
test('adaptive widths, columns and print orientation for 0–6 days',()=>{
 assert.deepEqual(Array.from({length:7},(_,i)=>parentExportLayout(i).columns),[1,1,2,3,3,3,3]);
 assert.deepEqual([1,2,3,5].map(i=>parentExportLayout(i).pixelWidth),[1080,1620,2160,2160]);
 assert.equal(parentExportLayout(2).orientation,'portrait');assert.equal(parentExportLayout(3).orientation,'landscape');
});
test('each date appears exactly once, grouped in rows of at most three',()=>{
 for(let n=1;n<=6;n++){const html=renderParentScheduleHtml(sample(n));const rows=[...html.matchAll(/<div class="day-row">(.*?)<\/section><\/div>/g)].map(m=>(m[1].match(/<section class="day">/g)||[]).length);assert.deepEqual(rows,Array.from({length:Math.ceil(n/3)},(_,i)=>Math.min(3,n-i*3)));assert.equal((html.match(/<section class="day">/g)||[]).length,n);}
});
test('last row two cards fills width, no dummy day',()=>{const h=renderParentScheduleHtml(sample(5));assert.match(h,/\.day-row \.day\{flex:1 1 0;min-width:0/);assert.equal((h.match(/<div class="day-row">/g)||[]).length,2);assert.doesNotMatch(h,/Sabtu/);});
test('compact joins contiguous identical sessions without mutating input',()=>{const rows=[lesson,next];assert.deepEqual(compactParentRows(rows),[{...lesson,end:'09:40'}]);assert.equal(lesson.end,'08:40');});
test('compact never joins different teachers, rooms, details, activities, gaps or explicit times',()=>{for(const other of [{...next,teachers:['A','C']},{...next,room:'OTHER'},{...next,detail:undefined},{...next,title:'Science'},{...next,kind:'break' as const},{...next,start:'09:00'},{...next,times:['08:40–09:40']},{...next,end:''}])assert.equal(compactParentRows([lesson,other]).length,2);});
test('compact preserves intervening break and school event',()=>{const b:ParentRow={...next,kind:'break',title:'Istirahat',teachers:[],room:''};assert.deepEqual(compactParentRows([lesson,b,{...lesson,start:'09:40',end:'10:40'}]),[lesson,b,{...lesson,start:'09:40',end:'10:40'}]);});
test('BC shares generated document, without changes to one-tap or caption flow',()=>{const browser=readFileSync('src/infrastructure/browser/parentScheduleExport.ts','utf8');const bc=readFileSync('src/components/ScheduleBroadcastPanel.tsx','utf8');assert.match(browser,/parentExportLayout\(schedule.days.length\)/);assert.match(browser,/parentRasterScale\(width,height\)/);assert.match(bc,/createParentBroadcastFile\(args.schedule,args.filename\)/);assert.match(bc,/files:\[file\],text:caption/);assert.match(bc,/downloadParentFile\(file\)/);});

test('normal raster stays at 3x; very dense weeks stay within pixel limits',()=>{assert.equal(parentRasterScale(720,1000),3);const s=parentRasterScale(720,3000);assert.ok(s<3&&s>=1);assert.ok(Math.ceil(720*s)*Math.ceil(3000*s)<=14_000_000);assert.throws(()=>parentRasterScale(720,9000));});
