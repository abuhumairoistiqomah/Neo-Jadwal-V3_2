import type { ScheduleItem, JadwalInsidentalItem, KalenderAkademikItem, LogIzinItem } from '../models';
import { buildEffectiveScheduleForDate, type EffectiveScheduleItem } from './effectiveSchedule';
import { teacherNames, overlaps, sessionRows, slotKey } from './datedTeacherSwap';
import { isDatedImportEmptySlot } from '../calendar';
import { normalizeImportKey } from '../scheduleImport';
import { parseScheduleClassMode } from './classMode';
export type DraftChange = {date:string; kelas:string; period:number; row:ScheduleItem|null; reason:string};
export type Draft = Record<string,DraftChange>;
export const dateSlotKey=(date:string,kelas:string,period:number)=>`${date}|${normalizeImportKey(kelas)}|${period}`;
export const addDays=(d:string,n:number)=>{const v=new Date(`${d}T00:00:00Z`);v.setUTCDate(v.getUTCDate()+n);return v.toISOString().slice(0,10)};
export const mondayOf=(d:string)=>addDays(d,-((new Date(`${d}T00:00:00Z`).getUTCDay()+6)%7));
export function withTeam(row:ScheduleItem,team:string[]):ScheduleItem {
  if(team.length<1||team.length>6||new Set(team.map(normalizeImportKey)).size!==team.length||team.some(t=>!t.trim()))throw Error('Tim harus berisi 1–6 guru berbeda.');
  return {...row,guru1:team[0]||'',guru2:team[1]||'',guru3:team[2]||'',guru4:team[3]||'',guru5:team[4]||'',guru6:team[5]||''};
}
export function setDraftRows(draft:Draft,date:string,rows:ScheduleItem[],next:ScheduleItem|null,reason:string):Draft {
  const result={...draft}; for(const row of rows){const k=dateSlotKey(date,row.kelas,row.jam_ke);result[k]={date,kelas:row.kelas,period:row.jam_ke,row:next?{...next,id:row.id,kelas:row.kelas,kelasgabung:rows.length>1?'Ya':next.kelasgabung,ruangan:next.ruangan===rows[0].ruangan?row.ruangan:next.ruangan,keterangan_khusus:next.keterangan_khusus===rows[0].keterangan_khusus?row.keterangan_khusus:next.keterangan_khusus}:null,reason};}return result;
}
export function swapDraft(draft:Draft,date:string,source:ScheduleItem[],target:ScheduleItem[],outgoing:string,incoming:string,reasonFor:(row:ScheduleItem)=>string):Draft {
  if(!source.length||!target.length||source.some(a=>target.some(b=>slotKey(a)===slotKey(b))))throw Error('Sesi swap tidak valid.');
  const replace=(row:ScheduleItem,a:string,b:string)=>{const t=teacherNames(row);if(!t.includes(a)||t.includes(b))throw Error('Guru tidak dapat ditukar pada tim ini.');return withTeam(row,t.map(x=>x===a?b:x));};
  let out={...draft}; for(const row of source)out=setDraftRows(out,date,[row],{...replace(row,outgoing,incoming),kelasgabung:source.length>1?'Ya':row.kelasgabung},reasonFor(row));for(const row of target)out=setDraftRows(out,date,[row],{...replace(row,incoming,outgoing),kelasgabung:target.length>1?'Ya':row.kelasgabung},reasonFor(row));return out;
}
export function effectiveDraftDay(date:string,schedules:ScheduleItem[],incidentals:JadwalInsidentalItem[],logs:LogIzinItem[],calendar:KalenderAkademikItem[],draft:Draft):EffectiveScheduleItem[]{
  const changes=Object.values(draft).filter(x=>x.date===date);if(!changes.length)return buildEffectiveScheduleForDate({date,schedules,jadwalInsidental:incidentals,logs,kalenderAkademik:calendar});
  const keys=new Set(changes.map(x=>dateSlotKey(date,x.kelas,x.period)));
  const inc=incidentals.filter(x=>!keys.has(dateSlotKey(x.tanggal,x.kelas,x.jam_ke)));
  const cal=calendar.filter(e=>!isDatedImportEmptySlot(e)||!keys.has(dateSlotKey(e.tanggal_mulai,e.kelas||'',Number(e.jp_mulai))));
  for(const x of changes){const id=dateSlotKey(date,x.kelas,x.period);if(x.row){const r=x.row;inc.push({...r,id:`draft:${id}`,tanggal:date,alasan:x.reason,tipe_insidental:'Perubahan Jadwal',replaceTeachers:true,specialNoteOverridden:true,classModeOverridden:true,roomCleared:!r.ruangan?.trim()});}else{cal.push({id:`draft:${id}`,tanggal_mulai:date,tanggal_selesai:date,nama_kegiatan:'JP kosong — Impor Jadwal',tipe:'Perubahan Jadwal',cakupan:'Kelas',kelas:x.kelas,jp_mulai:x.period,jp_selesai:x.period,status:'Aktif'});}}
  return buildEffectiveScheduleForDate({date,schedules,jadwalInsidental:inc,logs,kalenderAkademik:cal});
}
// Only changed sessions are checked; unrelated pre-existing conflicts are not new blockers.
export function draftConflicts(date:string,rows:EffectiveScheduleItem[],draft:Draft):string[]{
 const active=rows.filter(r=>r.isActive);const errors=new Set<string>();
 for(let i=0;i<active.length;i++)for(let j=i+1;j<active.length;j++){const a=active[i],b=active[j];if(!draft[dateSlotKey(date,a.kelas,a.jam_ke)]&&!draft[dateSlotKey(date,b.kelas,b.jam_ke)])continue;if(!overlaps(a,b))continue;const same=sessionRows(a,[a,b]).length===2&&parseScheduleClassMode(a.kelasgabung)!=='ALTERNATING';if(same&&normalizeImportKey(a.kelas)!==normalizeImportKey(b.kelas))continue;const shared=a.effectiveTeachers.filter(t=>b.effectiveTeachers.some(u=>normalizeImportKey(t)===normalizeImportKey(u)));if(shared.length||normalizeImportKey(a.kelas)===normalizeImportKey(b.kelas))errors.add(`${date}: ${a.kelas} JP ${a.jam_ke} / ${b.kelas} JP ${b.jam_ke}${shared.length?' — '+shared.join(', '):''}`);}
 return [...errors];
}
