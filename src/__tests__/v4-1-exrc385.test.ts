import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {buildBadalWorkloads, resolveBadalWeekRows, formatBadalLoadBreakdown, badalDailyPeriods} from '../domain/inval/badalWorkload';
import {buildEffectiveScheduleForDate} from '../domain/schedule/effectiveSchedule';
import {weeklyTeacherOptions, weeklyTeacherRankingContext} from '../domain/schedule/weeklyTeacherOptions';
import {effectiveDraftDay, setDraftRows, swapDraft, type Draft} from '../domain/schedule/weeklyMultiEdit';
import type {ScheduleItem, Teacher, JadwalInsidentalItem, LogIzinItem, KalenderAkademikItem} from '../domain/models';
const date='2026-12-14', tue='2026-12-15';
const teachers:Teacher[]=['A','B','C','D'].map(nama=>({nama,mapel_utama:'Math',rumpun:'MIPA',jenjang:'SD',tugas_tambahan:'',keterangan:''}));
function lesson(kelas:string,guru1:string,jam_ke=1,hari='Senin',guru2='',mapel='Math'):ScheduleItem {
 return {id:`${kelas}-${hari}-${jam_ke}`,kelas,guru1,guru2,guru3:'',guru4:'',guru5:'',guru6:'',kelasgabung:'Ya',hari,jam_ke,mapel,mulai:`${String(jam_ke+6).padStart(2,'0')}:40`,selesai:`${String(jam_ke+7).padStart(2,'0')}:40`};
}
const group=Array.from({length:5},(_,i)=>lesson(`0${i+1} MQ AKHWAT`,'A',1,'Senin','B'));
const target=lesson('06 INTER 2 A','C',2);
function options(schedules:ScheduleItem[],draft:Draft={},logs:LogIzinItem[]=[],cal:KalenderAkademikItem[]=[],inc:JadwalInsidentalItem[]=[],selected=date,seed=target,source:ScheduleItem[]=[seed]) {
 const resolve=(d:string)=>effectiveDraftDay(d,schedules,inc,logs,cal,draft);
 const rows=resolve(selected), weekRows=resolveBadalWeekRows(selected,d=>d===selected?rows:resolve(d));
 const ranking=weeklyTeacherRankingContext(teachers,rows,weekRows,selected,logs);
 return {ranking,opts:weeklyTeacherOptions({teachers,rows,target:seed,source,team:[seed.guru1],index:0,date:selected,logs,ranking})};
}
const pick=(result:ReturnType<typeof options>,name:string)=>result.opts.find(x=>x.value===name)!;
for(const size of [2,3,4,5])test(`${size} combined MQ rows = one JP per teacher, actual and projection distinct`,()=>{
 const result=options([...group.slice(0,size),target]);
 for(const n of ['A','B']) {const x=pick(result,n);assert.equal(x.dailyJP,1);assert.equal(x.weeklyJP,1);assert.equal(x.projectedDaily,2);assert.match(x.detail,/JP terisi hari ini: 1/);assert.match(x.detail,/Proyeksi setelah pilih: Hari 2 JP/);}
});
test('regular Badal and weekly editor agree on identical week, imported rows, calendar and badal',()=>{
 const schedules=[...group,target,lesson('06 INTER 2 A','A',3,'Selasa')];
 const inc:JadwalInsidentalItem[]=group.map((r,i)=>({...r,id:`inc${i}`,tanggal:date,alasan:'Pengayaan',tipe_insidental:'Perubahan Jadwal',replaceTeachers:true}));
 const logs:LogIzinItem[]=group.map((r,i)=>({id:`log${i}`,tanggal:date,jam_ke:1,kelas:r.kelas,mapel:r.mapel,guru_izin:'B',guru_pengganti:'D',alasan:'Izin'}));
 const cal:KalenderAkademikItem[]=[{id:'cal',tanggal_mulai:tue,tanggal_selesai:tue,nama_kegiatan:'Libur',tipe:'Libur',cakupan:'Kelas',kelas:'06 INTER 2 A',jp_mulai:3,jp_selesai:3,status:'Aktif'}];
 const regular=buildBadalWorkloads(resolveBadalWeekRows(date,d=>buildEffectiveScheduleForDate({date:d,schedules,jadwalInsidental:inc,logs,kalenderAkademik:cal})),date);
 const result=options(schedules,{},logs,cal,inc);
 for(const t of teachers){const key=t.nama.toLowerCase();assert.deepEqual(result.ranking.teacherDailyLoads.get(key),regular.teacherDailyLoads.get(key));assert.deepEqual(result.ranking.teacherWeeklyLoads.get(key),regular.teacherWeeklyLoads.get(key));}
 assert.equal(pick(result,'A').weeklyJP,1);assert.equal(pick(result,'B').dailyJP,0);assert.equal(pick(result,'D').dailyJP,1);
 assert.equal(formatBadalLoadBreakdown(regular.teacherWeeklyLoads.get('a')!),'2 asli, −1 kal, −0 izin, +0 Badal = 1 JP');
});
test('same JP across two dates counts twice weekly, not twice daily',()=>{
 const schedules=[...group,...group.map(r=>({...r,id:r.id+'t',hari:'Selasa'})),target];
 const result=options(schedules,{},[],[],[],tue,target,[]);const a=pick(result,'A');assert.equal(a.dailyJP,1);assert.equal(a.weeklyJP,2);assert.deepEqual(badalDailyPeriods(result.ranking.teacherDailyLoads.get('a')!,tue),[1]);
});
test('apply grouped replacement, undo and reset preserve one JP in each teacher load',()=>{
 const schedules=[...group,target];const d=setDraftRows({},date,group,{...group[0],guru1:'D'},'Pengayaan');
 assert.equal(Object.keys(d).length,5);const after=options(schedules,d);assert.equal(pick(after,'A').dailyJP,0);assert.equal(pick(after,'D').dailyJP,1);assert.equal(pick(after,'B').dailyJP,1);
 const undone=options(schedules,{});assert.equal(pick(undone,'A').dailyJP,1);assert.equal(pick(undone,'D').dailyJP,0);
});
test('swap of five combined rows with one same-JP session does not add JP',()=>{
 const other=lesson('06 INTER 2 A','C',1);const schedules=[...group,other];const result=options(schedules,{},[],[],[],date,other,[other]);assert.equal(pick(result,'A').projectedDaily,1);assert.match(pick(result,'A').detail,/Proyeksi setelah pilih: Hari 1 JP/);
 const after=options(schedules,swapDraft({},date,[other],group,'C','A',()=> 'Pengayaan'));assert.equal(pick(after,'A').dailyJP,1);assert.equal(pick(after,'C').dailyJP,1);assert.equal(pick(after,'B').dailyJP,1);
});
test('changing a lesson to non-teaching duty removes only the source teaching JP in projection',()=>{
 const schedules=[...group,target];const result=options(schedules,{},[],[],[],date,{...target,mapel:'Homeroom'},[target]);const c=pick(result,'C');assert.equal(c.dailyJP,1);assert.equal(c.projectedDaily,0);
 const extra=lesson('05 INTER 3 A','C',2);const retained=options([...schedules,extra],{},[],[],[],date,{...target,mapel:'Homeroom'},[target]);assert.equal(pick(retained,'C').dailyJP,1);assert.equal(pick(retained,'C').projectedDaily,1);
});
test('blank subject or ambiguous swap does not present a guessed projection',()=>{
 const empty=options([target],{},[],[],[],date,{...target,mapel:''},[target]);assert.equal(pick(empty,'A').projectionKnown,false);assert.match(pick(empty,'A').detail,/Proyeksi belum pasti/);
 const b1=lesson('03 INTER 1 I','A',2),b2={...lesson('04 INTER 1 I','A',2),mapel:'English'};const result=options([target,b1,b2]);assert.equal(pick(result,'A').projectionKnown,false);assert.equal(pick(result,'A').projectedDaily,1);
});
test('both consumers use shared week resolver and UI distinguishes changed class rows from JP',()=>{
 const normal=readFileSync('src/components/InputGuruPengganti.tsx','utf8'), multi=readFileSync('src/components/WeeklyEffectiveEditor.tsx','utf8');assert.match(normal,/resolveBadalWeekRows\(tanggal/);assert.match(multi,/resolveBadalWeekRows\(date/);assert.match(multi,/baris kelas berubah/);assert.match(multi,/Simpan Semua \(\$\{count\} baris\)/);
});
