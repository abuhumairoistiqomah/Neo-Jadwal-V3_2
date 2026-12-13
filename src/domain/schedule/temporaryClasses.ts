import type { ScheduleDataSnapshot } from '../../infrastructure/repositories/scheduleRepository';
import { buildEffectiveScheduleForDate } from './effectiveSchedule';
import { normalizeImportKey } from '../scheduleImport';
import { isClassMatch } from '../class';

export type TemporaryGender = 'IKHWAN' | 'AKHWAT';
export interface TemporaryClassWindow { active_from?: string | null; active_until?: string | null; is_active?: boolean | null }
export interface TemporaryClass extends TemporaryClassWindow { id:string; code:string; display_name:string; gender?:string|null; active_from:string; active_until:string }
export interface TemporaryTiming { start_time:string; end_time:string }
export interface TemporarySlot extends TemporaryTiming { schedule_date:string; period:number; subject:string; teacher_ids:string[]; room_id?:string|null }
export interface TemporaryAssignment { subject:string; teacher_ids:string[]; room_id?:string|null }
export const MAX_TEMPORARY_JP=6; // canonical period range in the current database and consumers
export const isTemporaryClass=(c:TemporaryClassWindow)=>Boolean(c.active_from||c.active_until);
export const classAvailableOn=(c:TemporaryClassWindow,date:string)=>c.is_active!==false&&(!isTemporaryClass(c)||Boolean(c.active_from&&c.active_until&&date&&c.active_from<=date&&date<=c.active_until));
export function temporaryStatus(c:TemporaryClassWindow,today:string):'Arsip'|'Terjadwal'|'Aktif' {
 return c.is_active===false||!c.active_until||today>c.active_until?'Arsip':c.active_from&&today<c.active_from?'Terjadwal':'Aktif';
}
export function visibleTemporaryClasses(classes:TemporaryClass[],dates:string[]):TemporaryClass[]{return classes.filter(c=>dates.some(d=>classAvailableOn(c,d)));}
export function dateRange(start:string,end:string):string[]{
 if(!/^\d{4}-\d{2}-\d{2}$/.test(start)||!/^\d{4}-\d{2}-\d{2}$/.test(end)||start>end)return [];
 const a=new Date(start+'T12:00:00Z'), b=new Date(end+'T12:00:00Z');
 if(!Number.isFinite(+a)||!Number.isFinite(+b)||a.toISOString().slice(0,10)!==start||b.toISOString().slice(0,10)!==end)return [];
 const out:string[]=[];for(let d=+a;d<=+b;d+=86400000)out.push(new Date(d).toISOString().slice(0,10));return out;
}
export function normalSchoolTimings(gender:TemporaryGender,date?:string):TemporaryTiming[]{
 const fri=Boolean(date&&new Date(date+'T12:00:00Z').getUTCDay()===5);
 // No grade is requested. Friday uses the general (non-grade 1/2) morning clock.
 const times=fri?(gender==='AKHWAT'?['07:00-07:15','07:15-08:15','08:30-09:30','09:30-10:30','13:00-14:00','14:00-15:00']:['07:00-07:15','07:15-08:15','08:15-09:15','09:30-10:30','13:00-14:00','14:00-15:00']):['07:00-07:40','07:40-08:40',gender==='AKHWAT'?'09:00-10:00':'08:40-09:40','10:00-11:00','11:00-12:00','13:00-14:00','14:00-15:00'];
 return times.map(t=>{const [start_time,end_time]=t.split('-');return {start_time,end_time};});
}
/** Temporary classes have teaching sessions only; index 0 is JP 1. */
export function normalTemporaryTimings(gender:TemporaryGender,date?:string):TemporaryTiming[]{return normalSchoolTimings(gender,date).slice(1);}
const timeValid=(s:string)=>/^([01]\d|2[0-3]):[0-5]\d$/.test(s);
export function timeIntervalsOverlap(a:TemporaryTiming,b:TemporaryTiming){return timeValid(a.start_time)&&timeValid(a.end_time)&&timeValid(b.start_time)&&timeValid(b.end_time)&&a.start_time<b.end_time&&b.start_time<a.end_time;}
export function timingError(t:TemporaryTiming[]):string|null{
 if(t.length<1||t.length>MAX_TEMPORARY_JP)return 'Jumlah JP harus 1–6 (batas mesin jadwal saat ini).';
 for(let i=0;i<t.length;i++){const r=t[i];if(!timeValid(r.start_time)||!timeValid(r.end_time)||r.start_time>=r.end_time)return `Waktu JP ${i+1} tidak valid.`;if(i&&t[i-1].end_time>r.start_time)return `JP ${i} dan ${i+1} bertumpang tindih atau tidak berurutan.`;}return null;
}
export function temporaryDisplayName(name:string,gender:TemporaryGender){
 const base=name.trim().replace(/\s+/g,' ');if(!base)return '';
 // Keep explicit matching suffix; append the selected division so existing gender-aware consumers work.
 return new RegExp(`(?:^|\\s)${gender}$`,'i').test(base)?base:`${base} ${gender}`;
}
export function buildTemporarySlots(dates:string[],gender:TemporaryGender,custom:TemporaryTiming[]|null,entries:Record<string,TemporaryAssignment>):TemporarySlot[]{
 const rows:TemporarySlot[]=[];if(!dates.length)throw Error('Rentang tanggal tidak valid.');
 for(const date of dates){const times=custom||normalTemporaryTimings(gender,date);const error=timingError(times);if(error)throw Error(error);
  for(let i=0;i<times.length;i++){const period=i+1;const e=entries[`${date}|${period}`];
   if(!e)continue;const subject=e.subject.trim(),team=e.teacher_ids.filter(Boolean);if(!subject&&!team.length&&!e.room_id)continue;
   if(!subject||!team.length)throw Error(`${date} JP ${period}: isi mapel dan minimal satu guru, atau kosongkan seluruh sesi.`);
   if(team.length>6||new Set(team).size!==team.length)throw Error(`${date} JP ${period}: tim guru tidak valid.`);
   rows.push({schedule_date:date,period,subject,teacher_ids:team,room_id:e.room_id||null,...times[i]});
  }
  // Do not silently discard filled entries when the JP count is reduced.
  for(const [key,e] of Object.entries(entries)){if(key.startsWith(date+'|')&&(Number(key.split('|')[1])<1||Number(key.split('|')[1])>times.length)&&(e.subject.trim()||e.teacher_ids.some(Boolean)||e.room_id))throw Error(`${date}: masih ada data di JP di luar jumlah yang dipilih. Kosongkan atau kembalikan jumlah JP.`);}
 }
 for(const [key,e] of Object.entries(entries)){if(!dates.includes(key.split('|')[0])&&(e.subject.trim()||e.teacher_ids.some(Boolean)||e.room_id))throw Error('Masih ada penugasan pada tanggal di luar rentang aktif.');}
 return rows;
}
export function temporaryConflictWarnings(rows:TemporarySlot[],snapshot:ScheduleDataSnapshot,teachers:ReadonlyArray<{id:string;full_name:string}>,ownClass?:string):string[]{
 const names=new Map(teachers.map(t=>[t.id,normalizeImportKey(t.full_name)]));const byDate=new Map<string,ReturnType<typeof buildEffectiveScheduleForDate>>();const warnings=new Set<string>();
 for(const row of rows){let effective=byDate.get(row.schedule_date);if(!effective){effective=buildEffectiveScheduleForDate({date:row.schedule_date,schedules:snapshot.schedules,jadwalInsidental:snapshot.jadwalInsidental,logs:snapshot.logs,kalenderAkademik:snapshot.kalenderAkademik});byDate.set(row.schedule_date,effective);}
  const team=new Set(row.teacher_ids.map(id=>names.get(id)).filter(Boolean));for(const item of effective){if(!item.isActive||(ownClass&&isClassMatch(item.kelas,ownClass)))continue;
   const timing={start_time:item.mulai?.slice(0,5)||'',end_time:item.selesai?.slice(0,5)||''};
   const overlap=timeIntervalsOverlap(row,timing)||((!timeValid(timing.start_time)||!timeValid(timing.end_time)||timing.start_time>=timing.end_time)&&item.jam_ke===row.period);if(!overlap)continue;
   const shared=item.effectiveTeachers.filter(n=>team.has(normalizeImportKey(n)));if(shared.length)warnings.add(`${row.schedule_date} JP ${row.period} (${row.start_time}–${row.end_time}): ${shared.join(', ')} sudah mengajar ${item.kelas} JP ${item.jam_ke} (${item.mulai}–${item.selesai}).`);
   if(row.room_id&&item.ruangan===row.room_id)warnings.add(`${row.schedule_date} JP ${row.period}: ruangan juga digunakan ${item.kelas} JP ${item.jam_ke}.`);
  }
 }
 return [...warnings];
}
