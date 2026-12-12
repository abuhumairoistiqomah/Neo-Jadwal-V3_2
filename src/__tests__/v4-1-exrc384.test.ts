import test from 'node:test';
import assert from 'node:assert/strict';
import {weeklyTeacherOptions,weeklyTeacherRankingContext} from '../domain/schedule/weeklyTeacherOptions';
import {effectiveDraftDay,setDraftRows,swapDraft,addDays,type Draft} from '../domain/schedule/weeklyMultiEdit';
import type {ScheduleItem,Teacher,LogIzinItem,KalenderAkademikItem} from '../domain/models';
const date='2026-12-14';
const t=(nama:string,gender='IKHWAN',mapel_utama='Math',rumpun='MIPA',jenjang='SD'):Teacher=>({nama,gender,mapel_utama,rumpun,jenjang,tugas_tambahan:'',keterangan:''});
const r=(kelas:string,guru1:string,jam_ke=1,hari='Senin',mapel='Math',guru2=''):ScheduleItem=>({id:kelas+hari+jam_ke,kelas,guru1,guru2,guru3:'',guru4:'',guru5:'',guru6:'',kelasgabung:'Tidak',hari,jam_ke,mulai:`${String(6+jam_ke).padStart(2,'0')}:00`,selesai:`${String(7+jam_ke).padStart(2,'0')}:00`,mapel});
const a=r('03 INTER 1 I','A');
function opts(teachers:Teacher[],schedule:ScheduleItem[],draft:Draft={},logs:LogIzinItem[]=[],calendar:KalenderAkademikItem[]=[],target=a,source:ScheduleItem[]=[target]){
 const week=Array.from({length:5},(_,i)=>effectiveDraftDay(addDays(date,i),schedule,[],logs,calendar,draft));
 const rows=week[0];const ranking=weeklyTeacherRankingContext(teachers,rows,week.flat(),date,logs);
 return weeklyTeacherOptions({teachers,rows,target,source,team:[target.guru1],index:0,date,logs,ranking});
}
const pick=(o:ReturnType<typeof opts>,name:string)=>o.find(x=>x.value===name)!;
test('gender first within free candidates, then subject/rumpun/jenjang, then load',()=>{
 const teachers=[t('A'),t('B','AKHWAT'),t('C','IKHWAN','Science'),t('D','IKHWAN','Math'),t('E','IKHWAN','English','Bahasa')];
 const o=opts(teachers,[a,r('04 INTER 1 I','D',2)]);assert.deepEqual(o.map(x=>x.value),['A','D','C','E','B']);assert.equal(pick(o,'D').score,170);assert.match(pick(o,'C').detail,/Serumpun/);
});
test('weekly load breaks daily ties, selected date plus other school days',()=>{
 const teachers=[t('A'),t('B'),t('C')];const o=opts(teachers,[a,r('04 INTER 1 I','B',2,'Selasa')]);assert.ok(o.findIndex(x=>x.value==='C')<o.findIndex(x=>x.value==='B'));assert.equal(pick(o,'B').dailyJP,0);assert.equal(pick(o,'B').weeklyJP,1);assert.equal(pick(o,'B').projectedWeekly,2);
});
test('combined rows and team teaching count unique JP per teacher, JP0 excluded',()=>{
 const b={...r('04 INTER 1 I','B',2,'Senin','Math','C'),kelasgabung:'Ya'},c={...b,kelas:'04 MQ IKHWAN',id:'c'};const o=opts([t('A'),t('B'),t('C')],[a,b,c,r('04 INTER 1 I','B',0,'Senin','Homeroom')]);assert.equal(pick(o,'B').dailyJP,1);assert.equal(pick(o,'C').dailyJP,1);assert.match(pick(o,'B').detail,/Harian: 1 JP · Mingguan: 1 JP/);
});
test('leave and badal plus academic cancellation are resolved before workloads',()=>{
 const b=r('04 INTER 1 I','B',2),c=r('05 INTER 1 I','B',3);const log:LogIzinItem={id:'l',tanggal:date,guru_izin:'B',alasan:'Izin',jam_ke:2,kelas:b.kelas,mapel:b.mapel,guru_pengganti:'C'};const cal:KalenderAkademikItem={id:'h',tanggal_mulai:date,tanggal_selesai:date,nama_kegiatan:'Libur',tipe:'Libur',cakupan:'Kelas',kelas:c.kelas,status:'Aktif'};const o=opts([t('A'),t('B'),t('C')],[a,b,c],{},[log],[cal]);assert.equal(pick(o,'B').dailyJP,0);assert.equal(pick(o,'C').dailyJP,1);
});
test('cross-day draft moves and clears change weekly load without committing',()=>{
 const b=r('04 INTER 1 I','B',2,'Selasa');const draft=setDraftRows({},addDays(date,1),[b],{...b,guru1:'C'},'Pengayaan');const o=opts([t('A'),t('B'),t('C')],[a,b],draft);assert.equal(pick(o,'B').weeklyJP,0);assert.equal(pick(o,'C').weeklyJP,1);
 const cleared=setDraftRows(draft,addDays(date,1),[b],null,'');assert.equal(pick(opts([t('A'),t('B'),t('C')],[a,b],cleared),'C').weeklyJP,0);
});
test('same-JP swap does not add a teaching JP, remains selectable',()=>{
 const b=r('04 INTER 1 I','B');const o=opts([t('A'),t('B')],[a,b]);assert.match(pick(o,'B').label,/SWAP/);assert.equal(pick(o,'B').projectedDaily,1);assert.equal(pick(o,'B').projectedWeekly,1);assert.equal(pick(o,'B').rank,4);
});
test('mixed gender combined classes have neutral preference',()=>{
 const other={...a,kelas:'03 INTER 3 A',id:'other'};const o=opts([t('A'),t('B','AKHWAT'),t('C','IKHWAN')],[a,other],{},[],[],a,[a,other]);assert.equal(pick(o,'B').genderRank,1);assert.equal(pick(o,'C').genderRank,1);
});
test('weekly limit is a recommendation penalty, not a disabled candidate',()=>{
 const teachers=[t('A'),t('B')];const heavy=['Senin','Selasa','Rabu','Kamis','Jumat'].flatMap(day=>[1,2,3,4,5,6].filter(j=>day!=='Senin'||j!==1).map(j=>r('04 INTER 1 I','B',j,day)));const o=opts(teachers,[a,...heavy]);assert.equal(pick(o,'B').weeklyJP,29);assert.match(pick(o,'B').warning||'',/24 JP/);assert.equal(pick(o,'B').rank,1);assert.equal(pick(o,'B').score,-80);
});
