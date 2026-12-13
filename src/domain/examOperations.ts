import {examSessionDisplay} from './examSessionGroups';
import {isExamLeaveRecords,type ExamLeaveRecord} from './examLeave';
/** WhatsApp links use only validated stored numbers, never free-text URLs. */
export function examWhatsAppUrl(phone:unknown,message:string):string|null {
 if(typeof phone!=='string')return null;
 const digits=phone.replace(/[^0-9]/g,'');
 if(!/^[1-9][0-9]{7,14}$/.test(digits))return null;
 return `https://wa.me/${digits}?text=${encodeURIComponent(message)}`;
}
export interface ExamLogLeave {id:string;name:string;phone:string|null;sessions:string[];status:string;reason:string;deleted:boolean;record?:ExamLeaveRecord}
export interface ExamLogBadal {timing_code?:string;start_time?:string;end_time?:string;supervisor_no?:1|2;session:string;room:string;original:string|null;substitute:string;phone:string|null;original_phone:string|null;note:string;deleted:boolean;waiting:boolean;gender?:string;subjects?:{class_name:string;subject:string}[]}
export interface ExamScheduleChangeBroadcast {original:string|null;timing_code:string;start_time:string;end_time:string;subjects:{class_name:string;subject:string}[]}
export type ExamScheduleBroadcastStatus = 'READY'|'SUPERSEDED'|'REMOVED'|'INACTIVE_SLOT'|'MASTER_MISMATCH'|'ACTIVE_BADAL'|'APPROVED_LEAVE'|'EFFECTIVE_MISMATCH';
export interface ExamScheduleChange {broadcast_status?:ExamScheduleBroadcastStatus;broadcast?:ExamScheduleChangeBroadcast;id:string;changed_at:string;action:'SLOT_SAVE'|'SLOT_SWAP'|'SLOT_DELETE';session:string;room:string;supervisor_no:1|2;original:string|null;replacement:string|null}
export function isExamScheduleChanges(v:unknown):v is ExamScheduleChange[] {
 return Array.isArray(v)&&v.every(c=>c&&typeof c.id==='string'&&typeof c.changed_at==='string'&&Number.isFinite(Date.parse(c.changed_at))&&['SLOT_SAVE','SLOT_SWAP','SLOT_DELETE'].includes(c.action)&&typeof c.session==='string'&&typeof c.room==='string'&&(c.supervisor_no===1||c.supervisor_no===2)&&(c.original===null||typeof c.original==='string')&&(c.replacement===null||typeof c.replacement==='string')&&(c.original!==null||c.replacement!==null)&&(c.broadcast_status===undefined||['READY','SUPERSEDED','REMOVED','INACTIVE_SLOT','MASTER_MISMATCH','ACTIVE_BADAL','APPROVED_LEAVE','EFFECTIVE_MISMATCH'].includes(c.broadcast_status))&&(c.broadcast_status===undefined||(c.broadcast_status==='READY')===(c.broadcast!==undefined))&&(c.broadcast===undefined||(c.replacement!==null&&c.broadcast&& (c.broadcast.original===null||typeof c.broadcast.original==='string')&&typeof c.broadcast.timing_code==='string'&&typeof c.broadcast.start_time==='string'&&typeof c.broadcast.end_time==='string'&&Array.isArray(c.broadcast.subjects)&&c.broadcast.subjects.every((s:unknown)=>s&&typeof s==='object'&&'class_name' in s&&typeof s.class_name==='string'&&'subject' in s&&typeof s.subject==='string'))));
}
export interface ExamLogDay {schedule_change_projection?:string;leaves:ExamLogLeave[];badal:ExamLogBadal[];schedule_changes?:ExamScheduleChange[]}
export function isExamLogDay(value:unknown):value is ExamLogDay {
 if(!value||typeof value!=='object')return false;
 const d=value as ExamLogDay;const str=(v:unknown)=>typeof v==='string';const nullable=(v:unknown)=>v===null||str(v);
 return Array.isArray(d.leaves)&&d.leaves.every(l=>l&&str(l.id)&&str(l.name)&&nullable(l.phone)&&Array.isArray(l.sessions)&&l.sessions.every(str)&&['PENDING','APPROVED','REJECTED'].includes(l.status)&&str(l.reason)&&typeof l.deleted==='boolean')&&Array.isArray(d.badal)&&d.badal.every(b=>b&&(b.supervisor_no===undefined||b.supervisor_no===1||b.supervisor_no===2)&&str(b.session)&&str(b.room)&&nullable(b.original)&&str(b.substitute)&&nullable(b.phone)&&nullable(b.original_phone)&&str(b.note)&&typeof b.deleted==='boolean'&&typeof b.waiting==='boolean');
}

export interface EditableExamLogDay extends ExamLogDay {event_id:string;date:string;updated_at:string;leaves:(ExamLogLeave&{record:ExamLeaveRecord})[];badal:(ExamLogBadal&{gender:string;subjects:{class_name:string;subject:string}[]})[]}
export function isEditableExamLogDay(v:unknown,eventId:string,date:string):v is EditableExamLogDay {
 if(!isExamLogDay(v))return false;const d=v as EditableExamLogDay;
 return (d.schedule_changes===undefined||isExamScheduleChanges(d.schedule_changes))&&d.event_id===eventId&&d.date===date&&typeof d.updated_at==='string'&&Number.isFinite(Date.parse(d.updated_at))&&d.leaves.every(l=>isExamLeaveRecords([l.record])&&l.record.id===l.id&&l.record.exam_date===date&&Boolean(l.record.teacher_id&&l.record.updated_at)&&l.record.status===l.status)&&d.badal.every(b=>typeof b.gender==='string'&&Array.isArray(b.subjects)&&b.subjects.every(s=>s&&typeof s.class_name==='string'&&typeof s.subject==='string'));
}
export function examSessionLabel(code:string):string{return examSessionDisplay(code);}
export function buildExamManagementLeaveMessage(args:{reason:string;date:string;selected:string[];available:string[]}):string {
 const selected=[...new Set(args.selected)];const all=Boolean(args.date)&&args.available.length>0&&args.available.every(x=>selected.includes(x))&&selected.length===args.available.length;
 const duration=all?`1 hari penuh (${args.date})`:selected.length?`${selected.length} sesi (${selected.map(examSessionLabel).join(', ')}) pada ${args.date}`:`[Sebutkan sesi/durasi izin${args.date?' pada '+args.date:''}]`;
 return ["Assalamu'alaikum, saya ingin meminta persetujuan izin kepada manajemen.",`Rincian alasan: ${args.reason.trim()||'[Jelaskan alasan izin secara spesifik]'}`,`Rincian berapa lama akan izin: ${duration}`].join('\n');
}
export function buildExamBadalReminder(args:{name:string;gender?:string|null;date:string;session:string;room:string;original:string|null;subjects:{class_name:string;subject:string}[]}):string {
 const honor=args.gender==='IKHWAN'?'Ustadz':args.gender==='AKHWAT'?'Ustadzah':'Ustadz/Ustadzah';
 const dateLabel=new Intl.DateTimeFormat('id-ID',{weekday:'long',day:'numeric',month:'long',year:'numeric',timeZone:'Asia/Jakarta'}).format(new Date(args.date+'T00:00:00+07:00'));
 const subjectGroups=new Map<string,string[]>();for(const p of args.subjects){const classes=subjectGroups.get(p.subject)||[];if(!classes.includes(p.class_name))classes.push(p.class_name);subjectGroups.set(p.subject,classes);}
 const detail=[...subjectGroups].map(([subject,classes])=>`${subject} (${classes.join(', ')})`).join('; ')||'—';
 return [`Assalamu'alaikum warahmatullahi wabarakatuh, ${honor} ${args.name.trim().replace(/\.+$/,'')}.`,`Afwan, ana ingin mengingatkan jadwal badal pengawas ujian yang tercatat untuk ${dateLabel} ya.`,`📚 Mata Pelajaran: ${detail}\n🏫 Kelas: ${[...new Set(args.subjects.map(s=>s.class_name))].join(', ')||'—'}\n🚪 Ruangan: ${args.room}\n🕒 Sesi: ${examSessionLabel(args.session)}\n👤 Menggantikan: ${args.original||'Belum ada pengawas asal'}`,`Jazakumullahu khairan atas kesediaannya membantu. Semoga Allah mudahkan aktivitas hari ini.`].join('\n\n');
}
