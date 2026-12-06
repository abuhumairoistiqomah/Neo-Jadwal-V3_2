import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {en,ar} from '../i18n/translations';
const read=(file:string)=>readFileSync(file,'utf8');
const component=(name:string)=>read(`src/components/${name}.tsx`);
test('weekly mobile focus is local, all days remain default and desktop grids remain unfiltered',()=>{
 for(const name of ['JadwalLengkap','JadwalKelas','JadwalRuangan']){
  const ui=component(name);assert.match(ui,/useState<ScheduleFocus>\("all"\)/);assert.match(ui,/<ScheduleDayFocus value=\{dayFocus\}/);assert.equal((ui.match(/\.filter\([^\n]*dayFocus==="all"/g)||[]).length,1);assert.match(ui,/neo-schedule-grid neo-freeze-first/);assert.match(ui,/neo-schedule-days/);
 }
 const picker=component('ui/ScheduleDayFocus');assert.match(picker,/md:hidden/);assert.match(picker,/aria-pressed/);assert.match(picker,/dates\[day\]===today/);assert.match(picker,/disabled=\{index===0\}/);assert.match(picker,/disabled=\{index===SCHOOL_DAYS.length-1\}/);assert.doesNotMatch(picker,/fetch\(|\.rpc\(|localStorage/);
});
test('normal teacher and class mode do not attach dated today metadata',()=>{
 assert.match(component('JadwalLengkap'),/dates=\{scheduleMode === "EFFECTIVE" \? focusDates : undefined\}/);
 assert.match(component('JadwalKelas'),/dates=\{scheduleViewMode === "THIS_WEEK" \? weekDateByDay : undefined\}/);
});
test('class PNG stages entire desktop grid and removes mobile presentation, cleans up on failure',()=>{
 const ui=component('JadwalKelas');assert.match(ui,/const staging = element.cloneNode\(true\)/);assert.match(ui,/grid\.style\.display = "block"/);assert.match(ui,/querySelectorAll<HTMLElement>\("\.neo-schedule-days"\)\.forEach\(node => node.remove\(\)\)/);assert.match(ui,/downloadElementAsPng\(\s*staging,/);assert.match(ui,/finally \{\s*exportHost.remove\(\)/);
 assert.match(component('JadwalLengkap'),/gridClone\.style\.display = "block"/);
});
test('calendar keeps existing repository and distinguishes missing data from empty day',()=>{
 const ui=component('EducationCalendar');assert.match(ui,/new EducationCalendarRepository\(\)\.list\(getStart\(year,month\),getEnd\(year,month\)\)/);assert.match(ui,/!loading&&!error&&eventsAt\(selectedDate\).length===0/);assert.match(ui,/aria-current=\{day===today\?"date"/);assert.match(ui,/onClick=\{goToday\}/);assert.match(ui,/neo-calendar-count sm:hidden/);
});
test('availability retains canonical filters and gives selected state accessibility',()=>{
 assert.match(component('JamKosongIndividu'),/aria-pressed=\{dayFilter === hari\}/);assert.match(component('TabelJamKosong'),/aria-pressed=\{selectedDay===day\}/);assert.match(component('JamKosongSemua'),/filteredFreeTeachers.length\} \/ \{freeTeachers.length/);
});
test('new static labels translate in both languages and CSS preserves existing status cells',()=>{
 for(const key of ['Tampilan hari','Semua hari','Hari sebelumnya','Hari berikutnya','Geser tabel untuk melihat jadwal lengkap.','Guru dengan jam kosong']){assert.ok(en[key]);assert.ok(ar[key]);}
 const css=read('src/index.css');assert.match(css,/\.neo-schedule-page \.neo-freeze-first/);assert.match(css,/\.neo-day-tabs button\[aria-pressed=true\]/);
});
