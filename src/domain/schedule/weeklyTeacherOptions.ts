import type { ScheduleItem, Teacher, LogIzinItem } from '../models';
import type { EffectiveScheduleItem } from './effectiveSchedule';
import {findMergeTargets} from './datedClassMerge';
import { overlaps, slotKey, findSwapTargets, teacherNames } from './datedTeacherSwap';
import { normalizeImportKey } from '../scheduleImport';
import { sortedClassNames } from './freePeriodSort';
import { teachingSessionSignature } from './teachingSession';
import { getGenderPreference, genderPreferenceRank } from '../classGender';
import { buildBadalWorkloads, emptyBadalWorkload, projectBadalSlots, isBadalTeachingSlot, formatBadalLoadBreakdown, badalDailyPeriods } from '../inval/badalWorkload';
import { buildInvalRecommendationDayIndex, isPendampingOfTargetClass, normalizeTeacherKey } from '../inval/recommendationPerformance';
import { checkIsITBA } from '../teacher';
import { RECOMMENDED_WEEKLY_JP_LIMIT } from '../../constants/schedule';

export function weeklyTeacherRankingContext(teachers:Teacher[], rows:EffectiveScheduleItem[], weekRows:EffectiveScheduleItem[], date:string, logs:LogIzinItem[]) {
 return {...buildBadalWorkloads(weekRows,date), dayIndex:buildInvalRecommendationDayIndex({teachers,effectiveSchedulesForDate:rows,logs,date})};
}
type RankingContext = ReturnType<typeof weeklyTeacherRankingContext>;


const same = (a:string,b:string) => normalizeImportKey(a) === normalizeImportKey(b);
const has = (names:string[],name:string) => names.some(n=>same(n,name));

/** Availability labels use the latest effective draft, not the recurring master. */
export function weeklyTeacherOptions(input:{teachers:Teacher[]; rows:EffectiveScheduleItem[]; target:ScheduleItem; source:ScheduleItem[]; team:string[]; index:number; date:string; logs:LogIzinItem[]; ranking?:RankingContext; referenceTeacher?:Teacher}) {
 const {teachers,rows,target,source,team,index,date,logs}=input;
 const ranking=input.ranking??weeklyTeacherRankingContext(teachers,rows,rows,date,logs);
 const reference=input.referenceTeacher??(source.length?teachers.find(t=>same(t.nama,teacherNames(source[0])[index]||'')):undefined);
 const classes=source.length?source.map(r=>r.kelas):[target.kelas];
 const active=rows.filter(r=>r.isActive);
 const overlapping=active.filter(r=>overlaps(target,r));
 const sourceKeys=new Set(source.map(slotKey));
 const oldTeam=source.length?teacherNames(source[0]):[];
 const names=[...new Set([...teachers.map(t=>t.nama),...team.filter(Boolean)])];
 return names.map(name=>{
  const current=overlapping.filter(r=>sourceKeys.has(slotKey(r))&&has(r.scheduledTeachers,name));
  const duties=overlapping.filter(r=>!sourceKeys.has(slotKey(r))&&(has(r.effectiveTeachers,name)||has(r.scheduledTeachers,name)));
  const groups=new Map<string,{classes:string[];label:string}>();
  for(const r of [...current,...duties]){
   const status=has(r.absentTeachers,name)?'Izin':has(r.substituteTeachers,name)?'Badal':sourceKeys.has(slotKey(r))?'Sesi ini':'Mengajar';
   const label=`${status}: ${r.mapel} · JP ${r.jam_ke} · ${r.mulai}–${r.selesai}`;
   // Use the same combined-session identity as the weekly editor.
   const key=`${label}|${teachingSessionSignature(r)}`;
   const group=groups.get(key)||{classes:[],label};group.classes.push(r.kelas);groups.set(key,group);
  }
  const details=[...groups.values()].map(g=>`${g.label} · ${sortedClassNames(g.classes).join(' + ')}`);
  const leave=overlapping.some(r=>has(r.absentTeachers,name))||logs.some(l=>l.tanggal===date&&same(l.guru_izin,name)&&Number(l.jam_ke)===Number(target.jam_ke));
  const proposed=team.map((n,i)=>i===index?name:n);
  const removed=oldTeam.filter(n=>!proposed.includes(n));
  const added=proposed.filter(n=>!oldTeam.includes(n));
  const swap=source.length>0&&removed.length===1&&added.length===1&&added[0]===name&&findSwapTargets(source,active,name).length>0;
  const merge=added.includes(name)&&findMergeTargets(source.length?source:target.kelas?[target]:[],active,[name]).length>0;
  const selectedElsewhere=team.some((n,i)=>i!==index&&same(n,name));
  const label=`${name} — ${details.length?details.join(' / '):leave?'Izin':'Kosong'}${swap?' · SWAP':''}${merge?' · GABUNG':''}${selectedElsewhere?' · Sudah dalam tim':''}`;
  const teacher=teachers.find(t=>same(t.nama,name));
  const key=normalizeTeacherKey(name);
  const daily=ranking.teacherDailyLoads.get(key)??emptyBadalWorkload();
  const weekly=ranking.teacherWeeklyLoads.get(key)??emptyBadalWorkload();
  const stats=ranking.dayIndex.teacherStatsByName.get(key);
  const genders=classes.map(c=>getGenderPreference(c,teacher?.gender));
  // Mixed divisions are neutral: never infer a preferred gender from the first class only.
  const gender=genders.every(g=>g==='MATCH')?'MATCH':genders.every(g=>g==='MISMATCH')?'MISMATCH':'UNKNOWN';
  const subject=(target.mapel||'').trim().toLowerCase();
  const main=(teacher?.mapel_utama||'').trim().toLowerCase();
  const semapel=!!subject&&!!main&&(main===subject||main.includes(subject)||subject.includes(main));
  const rumpun=(v:string|undefined)=>(v||'').split(',').map(x=>x.trim().toLowerCase()).filter(Boolean);
  const serumpun=rumpun(teacher?.rumpun).some(r=>rumpun(reference?.rumpun).includes(r));
  const sejenjang=!!teacher?.jenjang&&!!reference?.jenjang&&teacher.jenjang===reference.jenjang;
  const itba=checkIsITBA(teacher);
  const period=Number(target.jam_ke);
  const companion=isPendampingOfTargetClass(stats?.pendampingClassesByPeriod.get(period)||[],classes);
  // Project the candidate using the same unique date+JP set as regular Badal.
  // A swap removes only the actual teaching slot that the candidate relinquishes;
  // another class or Badal at that JP keeps the slot occupied. Multiple swap targets
  // are ambiguous until the admin picks one, so do not advertise a guessed load.
  const swapGroups=swap?findSwapTargets(source,active,name):[];
  const released=swapGroups.length===1?swapGroups[0]:[];
  const releaseKeys=new Set(released.map(slotKey));
  const releasedPeriod=Number(released[0]?.jam_ke);
  const targetTeaching=isBadalTeachingSlot(period,target.mapel);
  const effectiveTeaching=(r:EffectiveScheduleItem)=>isBadalTeachingSlot(Number(r.jam_ke),r.mapel)&&has(r.effectiveTeachers,name);
  const canRelease=released.length>0&&active.some(r=>releaseKeys.has(slotKey(r))&&effectiveTeaching(r))
    &&!active.some(r=>Number(r.jam_ke)===releasedPeriod&&!releaseKeys.has(slotKey(r))&&effectiveTeaching(r));
  const sourceTeaching=active.some(r=>sourceKeys.has(slotKey(r))&&effectiveTeaching(r));
  const keepsOtherTeaching=active.some(r=>Number(r.jam_ke)===period&&!sourceKeys.has(slotKey(r))&&effectiveTeaching(r));
  const projectionKnown=!!target.kelas&&!!subject&&!leave&&!selectedElsewhere&&(!duties.length||swapGroups.length===1);
  const projected=(load:ReturnType<typeof emptyBadalWorkload>)=>{
   if(!projectionKnown)return load.jpEfektif;
   const slots=projectBadalSlots(load,date,targetTeaching?[period]:[]);
   if(canRelease&&(!targetTeaching||releasedPeriod!==period))slots.delete(`${date}|${releasedPeriod}`);
   if(!targetTeaching&&sourceTeaching&&!keepsOtherTeaching)slots.delete(`${date}|${period}`);
   return slots.size;
  };
  const projectedDaily=projected(daily), projectedWeekly=projected(weekly);
  let score=(semapel?100:0)+(serumpun?50:0)+(sejenjang?20:0)-(teacher?.wali_kelas?15:0)-(teacher?.is_manajemen?100:0);
  if(companion)score+=160;
  if(itba)score+=(stats?.assistingNonCorePeriods.has(period)?15:5)-(stats?.isPendampingOnDay?0:50);
  if(daily.jpEfektif>5)score-=150;
  if(projectedWeekly>RECOMMENDED_WEEKLY_JP_LIMIT)score-=250;
  const fit=[semapel?'Semapel':'',serumpun?'Serumpun':'',sejenjang?'Sejenjang':'',gender==='MATCH'?'Gender sesuai':gender==='MISMATCH'?'Gender berbeda':'Gender netral/tidak diketahui'].filter(Boolean).join(' · ');
  const periods=badalDailyPeriods(daily,date);
  const projection=projectionKnown?`Proyeksi setelah pilih: Hari ${projectedDaily} JP · Minggu ${projectedWeekly} JP`:'Proyeksi belum pasti';
  const detail=`Harian: ${daily.jpEfektif} JP · Mingguan: ${weekly.jpEfektif} JP${input.ranking?'':' (data parsial)'} · JP terisi hari ini: ${periods.join(', ')||'—'} | Hari: ${formatBadalLoadBreakdown(daily)} | Minggu: ${formatBadalLoadBreakdown(weekly)} | ${projection} · ${fit}`;
  const warning=[leave?'Ada catatan izin pada slot terkait.':'',projectedWeekly>RECOMMENDED_WEEKLY_JP_LIMIT?`Proyeksi melebihi rekomendasi ${RECOMMENDED_WEEKLY_JP_LIMIT} JP/minggu.`:''].filter(Boolean).join(' ');
  // Keep the current teacher visible, then mirror Badal's free / ITBA / high-load
  // groups. Busy remains selectable for Smart Swap, leave is advisory here.
  const rank=current.length?0:leave?5:duties.length?4:daily.jpEfektif>5?3:itba&&!stats?.isPendampingOnDay?2:1;
  return {value:name,label,detail,warning:warning||undefined,rank,genderRank:genderPreferenceRank(gender),score,dailyJP:daily.jpEfektif,weeklyJP:weekly.jpEfektif,projectedDaily,projectedWeekly,projectionKnown};
 }).sort((a,b)=>a.rank-b.rank||b.genderRank-a.genderRank||b.score-a.score||a.projectedDaily-b.projectedDaily||a.projectedWeekly-b.projectedWeekly||a.value.localeCompare(b.value,'id',{numeric:true}));
}
