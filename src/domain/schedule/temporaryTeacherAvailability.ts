import type {ScheduleDataSnapshot} from '../../infrastructure/repositories/scheduleRepository';
import type {ScheduleImportTeacherMaster} from '../scheduleImport';
import {normalizeImportKey} from '../scheduleImport';
import {buildEffectiveScheduleForDate,type EffectiveScheduleItem} from './effectiveSchedule';
import {buildBadalWorkloads,resolveBadalWeekRows,emptyBadalWorkload} from '../inval/badalWorkload';
import type {ApprovedLeavePeriodAvailability} from '../inval/recommendationPerformance';
import {normalizeSchoolGender} from '../classGender';
import {resolveSubstituteAvailability,type SubstituteConstraint} from '../substituteAvailability';
import {normalSchoolTimings,timeIntervalsOverlap,type TemporaryTiming,type TemporarySlot,type TemporaryGender} from './temporaryClasses';
import {normalizeDateString} from '../date';
import {isClassMatch} from '../class';

const has=(names:string[],name:string)=>names.some(n=>normalizeImportKey(n)===normalizeImportKey(name));
const clock=(r:EffectiveScheduleItem)=>({start_time:r.mulai?.slice(0,5)||'',end_time:r.selesai?.slice(0,5)||''});
const validClock=(t:TemporaryTiming)=>/^([01]\d|2[0-3]):[0-5]\d$/.test(t.start_time)&&/^([01]\d|2[0-3]):[0-5]\d$/.test(t.end_time)&&t.start_time<t.end_time;
type Target=TemporaryTiming & {period:number;normalPeriod?:boolean};
const intersects=(target:Target,r:EffectiveScheduleItem)=>(target.normalPeriod&&target.period===Number(r.jam_ke))|| (validClock(clock(r))?timeIntervalsOverlap(target,clock(r)):target.period===Number(r.jam_ke));
export function buildTemporaryTeacherDay(snapshot:ScheduleDataSnapshot,date:string,approved:ApprovedLeavePeriodAvailability[],constraints:SubstituteConstraint[]){
 const cache=new Map<string,EffectiveScheduleItem[]>();
 const resolve=(d:string)=>{let rows=cache.get(d);if(!rows){rows=buildEffectiveScheduleForDate({date:d,schedules:snapshot.schedules,jadwalInsidental:snapshot.jadwalInsidental,logs:snapshot.logs,kalenderAkademik:snapshot.kalenderAkademik});cache.set(d,rows);}return rows;};
 return {date,rows:resolve(date),logs:snapshot.logs.filter(l=>normalizeDateString(l.tanggal)===date),approved:approved.filter(l=>l.date===date),constraints,loads:buildBadalWorkloads(resolveBadalWeekRows(date,resolve),date)};
}
type Day=ReturnType<typeof buildTemporaryTeacherDay>;
/** Actual interval for duties, normal period clock for approved FREE leave/restrictions. */
function affectedNormalPeriods(target:Target,date:string,gender:unknown):number[]{
 const g=normalizeSchoolGender(gender);const genders:TemporaryGender[]=g==='UNKNOWN'?['IKHWAN','AKHWAT']:[g];
 const periods=new Set<number>();for(const sex of genders)normalSchoolTimings(sex,date).forEach((t,i)=>{if(timeIntervalsOverlap(target,t))periods.add(i);});return [...periods];
}
export function temporaryTeacherOptions(day:Day,teachers:ScheduleImportTeacherMaster[],target:Target,gender:TemporaryGender){
 return teachers.filter(t=>t.is_active!==false).map(t=>{
  const name=t.full_name;const duties=day.rows.filter(r=>r.isActive&&intersects(target,r)&&has(r.effectiveTeachers,name));
  const groups=new Map<string,{label:string;classes:Set<string>}>();
  for(const r of duties){const status=has(r.substituteTeachers,name)?'Badal':r.source==='MASTER'?'Mengajar':'Insidental';const label=`${status}: ${r.mapel} · JP ${r.jam_ke} · ${r.mulai}–${r.selesai}`;const group=groups.get(label)||{label,classes:new Set<string>()};group.classes.add(r.kelas);groups.set(label,group);}
  const periods=affectedNormalPeriods(target,day.date,t.gender);
  if(target.normalPeriod&&!periods.includes(target.period))periods.push(target.period);
  const leave=day.approved.some(l=>l.teacherId===t.id&&periods.includes(l.period))||day.rows.some(r=>intersects(target,r)&&has(r.absentTeachers,name))||day.logs.some(l=>{
   if(normalizeImportKey(l.guru_izin)!==normalizeImportKey(name))return false;
   const matching=day.rows.filter(r=>isClassMatch(r.kelas,l.kelas)&&Number(r.jam_ke)===Number(l.jam_ke));
   return matching.length?matching.some(r=>intersects(target,r)):periods.includes(Number(l.jam_ke));
  });
  const restrictions=periods.flatMap(period=>resolveSubstituteAvailability({teacherId:t.id,date:day.date,period,constraints:day.constraints}).matchingConstraints);
  const details=[...groups.values()].map(g=>`${g.label} · ${[...g.classes].join(' + ')}`);
  const dutyStatus=details.length?details.join(' / '):'';
  const issues=[leave?'Izin pada waktu terkait':'',dutyStatus,restrictions.length?'Ada batasan ketersediaan guru':''].filter(Boolean);
  const k=name.trim().toLowerCase();const daily=day.loads.teacherDailyLoads.get(k)??emptyBadalWorkload(),weekly=day.loads.teacherWeeklyLoads.get(k)??emptyBadalWorkload();
  const mismatch=normalizeSchoolGender(t.gender)!=='UNKNOWN'&&normalizeSchoolGender(t.gender)!==gender;
  const status=issues.join(' / ')||'Kosong';
  const occupied=[...new Set(day.rows.filter(r=>r.isActive&&has(r.effectiveTeachers,name)).map(r=>Number(r.jam_ke)))].sort((a,b)=>a-b);
  return {value:t.id,label:`${name} — ${status}`,detail:`JP ${target.period} · ${target.start_time}–${target.end_time} · Terisi: ${occupied.join(', ')||'—'} · Harian: ${daily.jpEfektif} JP · Mingguan: ${weekly.jpEfektif} JP${mismatch?' · Gender berbeda':''}`,warning:issues.length?'Periksa sebelum memilih; guru tidak kosong.':undefined,issues,rank:issues.length?1:0,genderRank:mismatch?1:0,daily:daily.jpEfektif,weekly:weekly.jpEfektif};
 }).sort((a,b)=>a.rank-b.rank||a.genderRank-b.genderRank||a.daily-b.daily||a.weekly-b.weekly||a.label.localeCompare(b.label,'id'));
}
/** Same candidate evidence on save, including approved leave on FREE slots. */
export function temporaryTeacherWarnings(rows:TemporarySlot[],snapshot:ScheduleDataSnapshot,teachers:ScheduleImportTeacherMaster[],approved:ApprovedLeavePeriodAvailability[],constraints:SubstituteConstraint[],gender:TemporaryGender,normalPeriod=false):string[]{
 const days=new Map<string,Day>();const warnings=new Set<string>();
 for(const row of rows){let day=days.get(row.schedule_date);if(!day){day=buildTemporaryTeacherDay(snapshot,row.schedule_date,approved,constraints);days.set(row.schedule_date,day);}
  const options=temporaryTeacherOptions(day,teachers,{...row,normalPeriod},gender);for(const id of row.teacher_ids){const o=options.find(x=>x.value===id);if(!o)warnings.add(`${row.schedule_date} JP ${row.period}: guru tidak tersedia di master aktif (${id}).`);else if(o.issues.length)warnings.add(`${row.schedule_date} JP ${row.period}: ${o.label}`);}
 }return [...warnings];
}
