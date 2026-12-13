import {getSchoolTodayISO} from '../date';
import type {ParentSchedule} from './parentScheduleExport';
export interface ScheduleBroadcast { id:string; body:string; expires_on:string; enabled:boolean; updated_at:string; class_ids?:string[] }
export interface BroadcastClass {id:string; name:string; grade_level:number|null; program:string|null; available:boolean}
export interface BroadcastDraft {body:string; expires_on:string; enabled:boolean; class_ids:string[]}
export function activeBroadcasts(rows:ScheduleBroadcast[],now=new Date()):ScheduleBroadcast[]{
 const today=getSchoolTodayISO(now);
 return rows.filter(r=>r.enabled&&r.expires_on>=today&&r.body.trim()).sort((a,b)=>b.updated_at.localeCompare(a.updated_at)||a.id.localeCompare(b.id));
}
export function broadcastClassGroup(c:BroadcastClass):string {
 if(c.program==='TEMPORARY')return 'Sementara';
 return c.grade_level==null?'Lainnya':c.grade_level<=6?'SD':c.grade_level<=9?'SMP':'SMA';
}
export function renderBroadcast(body:string,schedule:ParentSchedule):string {
 const fmt=(s:string)=>new Intl.DateTimeFormat('id-ID',{day:'numeric',month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(s+'T12:00:00Z'));
 const days=schedule.days; const dates=days.map(d=>fmt(d.date));
 const period=dates.length>1?`${dates[0]} – ${dates[dates.length-1]}`:dates[0]||'';
 const vars:Record<string,string>={kelas:schedule.className,periode:period,hari:days.map(d=>d.name).join(', '),tanggal:period};
 return body.replace(/\{(kelas|periode|hari|tanggal)\}/g,(_,key:string)=>vars[key]);
}
export function broadcastLabel(b:ScheduleBroadcast):string {return b.body.trim().replace(/\s+/g,' ').slice(0,100);}
