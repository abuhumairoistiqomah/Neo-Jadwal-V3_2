import {examSessionBase,examSessionGroup,examGroupIcon,compareExamSessionCodes} from './examSessionGroups';
import type {ExamLogDay} from './examOperations';
import {examSessionLabel} from './examOperations';
import {expandExamTimingSessions,examTimingCode,type ExamCalendarSession,type ExamReadSlot} from './examSchedule';
import {sortExamRoomCodes,compareExamRoomCodes} from './examRoomOrder';
import {validExamDate} from './examFoundation';
import {getPublicScheduleUrl} from './whatsappPublicUrl';

export function examBroadcastDate(date:string):string {
 if(!validExamDate(date))throw new Error('Invalid exam date');
 return new Intl.DateTimeFormat('id-ID',{weekday:'long',day:'numeric',month:'long',year:'numeric',timeZone:'Asia/Jakarta'}).format(new Date(date+'T00:00:00+07:00'));
}
const clean=(s:string)=>s.replace(/[\r\n]+/g,' ').trim();
const subjectNames=(rows:{subject:string}[])=>[...new Set(rows.map(r=>clean(r.subject)).filter(Boolean))].join(' / ');
const sessionOrder=(a:string,b:string)=>a.localeCompare(b,'en',{numeric:true});
export function examBroadcastScheduleChanges(day:ExamLogDay){
 return (day.schedule_changes||[]).filter(c=>c.broadcast&&c.replacement?.trim()&&!day.badal.some(b=>!b.deleted&&b.session===c.session&&b.room===c.room&&(b.supervisor_no||1)===c.supervisor_no)).slice().sort((a,b)=>sessionOrder(a.session,b.session)||compareExamRoomCodes(a.room,b.room)||a.supervisor_no-b.supervisor_no);
}
/** Only effective replacements and verified schedule changes. No private leave details by default. */
export function buildExamBadalBroadcast(date:string,day:ExamLogDay,includeReasons=false):string {
 const badal=day.badal.filter(b=>!b.deleted&&!b.waiting&&b.substitute.trim()).slice().sort((a,b)=>sessionOrder(a.session,b.session)||compareExamRoomCodes(a.room,b.room)||(a.supervisor_no||1)-(b.supervisor_no||1));
 const changes=examBroadcastScheduleChanges(day);
 if(!badal.length&&!changes.length)return '';
 const groups=new Map<string,string[]>();
 for(const b of badal){
  const active=day.leaves.filter(l=>!l.deleted&&l.status==='APPROVED'&&l.name===b.original&&l.sessions.includes(b.session));
  const categories=[...new Set(active.map(l=>includeReasons&&l.reason.trim()?clean(l.reason):l.record?.category==='SCHOOL_DUTY'?'Tugas sekolah':'Izin'))];
  const heading=b.original?`*${clean(b.original)}*${categories.length?' - '+categories.join(' / '):''}`:'*Penugasan baru (belum ada pengawas asal)*';
  const items=groups.get(heading)||[];
  const subjects=b.subjects||[];
  const classes=[...new Set(subjects.map(s=>clean(s.class_name)).filter(Boolean))].join(' + ');
  items.push(`${items.length+1}. *${[examGroupIcon(examSessionGroup(b.timing_code||b.session)),examSessionLabel(b.timing_code||b.session)].filter(Boolean).join(' ')}*${b.start_time&&b.end_time?` (${b.start_time.slice(0,5).replace(':','.')}-${b.end_time.slice(0,5).replace(':','.')})`:''} (${clean(b.room)} · Pengawas ${b.supervisor_no||1}${classes?' · '+classes:''}${subjectNames(subjects)?' - '+subjectNames(subjects):''}) ${b.original?'digantikan oleh':'ditugaskan kepada'} *${clean(b.substitute)}*`);
  groups.set(heading,items);
 }
 const scheduleGroups=new Map<string,string[]>();
 for(const c of changes){
  const info=c.broadcast!;
  const heading=info.original?`*${clean(info.original)}* - Perubahan jadwal`:'*Penugasan baru - Perubahan jadwal*';
  const items=scheduleGroups.get(heading)||[];
  const classes=[...new Set(info.subjects.map(s=>clean(s.class_name)).filter(Boolean))].join(' + ');
  const label=[examGroupIcon(examSessionGroup(info.timing_code)),examSessionLabel(info.timing_code)].filter(Boolean).join(' ');
  items.push(`${items.length+1}. *${label}* (${info.start_time.slice(0,5).replace(':','.')}-${info.end_time.slice(0,5).replace(':','.')}) (${clean(c.room)} · Pengawas ${c.supervisor_no}${classes?' · '+classes:''}${subjectNames(info.subjects)?' - '+subjectNames(info.subjects):''}) ${info.original?'digantikan oleh':'ditugaskan kepada'} *${clean(c.replacement!)}*`);
  scheduleGroups.set(heading,items);
 }
 return [`*Hal: Guru Pengganti (Ujian)*`,`Bismillah. Berikut nama - nama guru pengganti dan penugasan baru${changes.length?', termasuk perubahan jadwal ujian,':''} hari *${examBroadcastDate(date)}*.\nInfo lebih lanjut, buka di situs jadwal digital: ${getPublicScheduleUrl()}`, ...[...groups].map(([heading,items])=>[heading,...items].join('\n')),...(scheduleGroups.size?['*PERUBAHAN JADWAL UJIAN*',...[...scheduleGroups].map(([heading,items])=>[heading,...items].join('\n'))]:[])].join('\n\n');
}
export interface ExamBroadcastSession {code:string;start:string;end:string;homeroom:string|null;rooms:{room:string;subjects:string;names:string[]}[];controllers:{area:string;name:string}[]}
/** Registered but unused rooms stay blank; unfilled active positions explicitly show Waiting. */
export function examBroadcastSessions(date:string,sessions:ExamCalendarSession[],rooms:string[],rows:ExamReadSlot[]):ExamBroadcastSession[]{
 const day=expandExamTimingSessions(sessions).filter(s=>s.exam_date===date);
 const time=(s:string)=>s.slice(0,5).replace(':','.');
 const active=rows.filter(r=>r.exam_date===date);
 return day.filter(s=>s.session_code!=='HR'&&active.some(r=>examSessionBase(r.session_code)===examSessionBase(s.session_code))).sort((a,b)=>a.start_time.localeCompare(b.start_time)||sessionOrder(a.session_code,b.session_code)).map(s=>{
  const matching=active.filter(r=>examTimingCode(r)===s.session_code);
  const allRooms=sortExamRoomCodes([...new Set([...rooms,...matching.filter(r=>r.duty_kind!=='CONTROLLING').map(r=>r.room_code)])]);
  return {code:s.session_code,start:time(s.start_time),end:time(s.end_time),homeroom:examSessionBase(s.session_code)==='S1'&&s.start_time.slice(0,5)>'07:00'?`07.00-${time(s.start_time)}`:null,
   rooms:allRooms.map(room=>{const slots=matching.filter(r=>r.duty_kind!=='CONTROLLING'&&r.room_code===room).sort((a,b)=>(a.supervisor_no||1)-(b.supervisor_no||1));return {room,subjects:subjectNames(slots.flatMap(r=>r.subjects)),names:slots.map(r=>r.leave_approved||!r.teacher_id||!r.teacher_name?'WAITING':clean(r.teacher_name))};}),
   controllers:matching.filter(r=>r.duty_kind==='CONTROLLING').map(r=>({area:clean(r.room_code.replace(/^CONTROLLING\s*[—-]\s*/i,'')),name:r.leave_approved?`WAITING (${clean(r.teacher_name||'—')} izin)` :clean(r.teacher_name||'WAITING')})).sort((a,b)=>compareExamRoomCodes(a.area,b.area)||a.name.localeCompare(b.name))};
 });
}
export function buildExamSupervisorBroadcast(date:string,title:string,s:ExamBroadcastSession):string {
 return [`*${examBroadcastDate(date).toUpperCase()}*`,`*${clean(title).toUpperCase()}*`,'',...(s.homeroom?[`${s.homeroom} : HOMEROOM TEACHER SESSION`]:[]),`${s.start}-${s.end} : UJIAN TULIS ${examSessionLabel(s.code).toUpperCase()}`,'',`*CONTROLLING*`,...(s.controllers.length?s.controllers.map((c,i)=>`${i+1}. ${c.area} — ${c.name}`):['—']),'',`*PENGAWAS UJIAN ${examSessionLabel(s.code).toUpperCase()}*`,...s.rooms.map((r,i)=>`${i+1}. ${r.room}${r.names.length?` — ${r.subjects||'—'} (${r.names.join(' + ')})`:''}`)].join('\n');
}

/** One copy button per logical session; legacy shared sessions retain their existing BC. */
export interface ExamBroadcastGroup {code:string;parts:ExamBroadcastSession[]}
export function groupExamBroadcastSessions(sessions:ExamBroadcastSession[]):ExamBroadcastGroup[]{
 const grouped=new Map<string,ExamBroadcastSession[]>();
 for(const s of sessions){const code=examSessionBase(s.code);grouped.set(code,[...(grouped.get(code)||[]),s]);}
 return [...grouped].sort(([a],[b])=>compareExamSessionCodes(a,b)).map(([code,parts])=>({code,parts:parts.sort((a,b)=>Number(examSessionGroup(b.code)==='IKHWAN')-Number(examSessionGroup(a.code)==='IKHWAN')||compareExamSessionCodes(a.code,b.code))}));
}
export function examBroadcastTimeLabel(s:ExamBroadcastSession):string {
 const group=examSessionGroup(s.code);
 return group==='SHARED'?`${s.start}–${s.end}`:`${examGroupIcon(group)} Sesi ${group}: ${s.start} - ${s.end}`;
}
export function examBroadcastGroupRooms(g:ExamBroadcastGroup){
 return sortExamRoomCodes([...new Set(g.parts.flatMap(s=>s.rooms.map(r=>r.room)))]).map(room=>({room,assignments:g.parts.flatMap(s=>s.rooms.filter(r=>r.room===room&&r.names.length).map(r=>({...r,code:s.code,icon:examGroupIcon(examSessionGroup(s.code))})))}));
}
export function buildExamGroupedSupervisorBroadcast(date:string,title:string,g:ExamBroadcastGroup):string {
 if(g.parts.length===1&&examSessionGroup(g.parts[0].code)==='SHARED')return buildExamSupervisorBroadcast(date,title,g.parts[0]);
 const rooms=examBroadcastGroupRooms(g);
 const lines=[`*${examBroadcastDate(date).toUpperCase()}*`,`*${clean(title).toUpperCase()}*`,''];
 for(const s of g.parts){if(s.homeroom)lines.push(`${s.homeroom} : HOMEROOM TEACHER SESSION ${examGroupIcon(examSessionGroup(s.code))} ${examSessionGroup(s.code)}`);}
 lines.push(...g.parts.map(examBroadcastTimeLabel),'','*CONTROLLING*');
 const controllers=g.parts.flatMap(s=>s.controllers.map(c=>`${examGroupIcon(examSessionGroup(s.code))} ${c.area} — ${c.name}`));
 lines.push(...(controllers.length?controllers.map((c,i)=>`${i+1}. ${c}`):['—']),'',`*PENGAWAS UJIAN ${examSessionLabel(g.code).toUpperCase()}*`);
 rooms.forEach(r=>{const assignments=r.assignments.map(a=>`${a.icon} ${a.subjects||'—'} (${a.names.join(' + ')})`);lines.push(`${rooms.indexOf(r)+1}. ${r.room}${assignments.length?' — '+assignments.join(' | '):''}`);});
 return lines.join('\n');
}
