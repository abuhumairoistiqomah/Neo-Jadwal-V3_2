import type {ExamCalendarSession, PublicExamEvent} from './examSchedule';
export type ExamLeaveCategory='PERSONAL'|'SCHOOL_DUTY';
export type ExamLeaveDecision='APPROVED'|'REJECTED';
export interface ExamLeaveInput {eventId:string;teacherId:string;date:string;sessions:string[];category:ExamLeaveCategory;reason:string}
export interface ExamLeaveRecord {id:string;teacher_id?:string;updated_at?:string;teacher_name:string;exam_date:string;session_codes:string[];category:ExamLeaveCategory;reason:string;status:'PENDING'|ExamLeaveDecision;created_at:string;decided_at:string|null;decision_note:string|null;duties:{session_code:string;room_code:string}[]}
export function validExamLeave(input:ExamLeaveInput,event:PublicExamEvent,calendar:ExamCalendarSession[],today:string):boolean {
 return event.id===input.eventId&&event.status==='PUBLISHED'&&Boolean(input.teacherId)&&input.date>=today&&input.date>=event.date_start&&input.date<=event.date_end&&input.sessions.length>0&&new Set(input.sessions).size===input.sessions.length&&input.sessions.every(code=>calendar.some(s=>s.exam_date===input.date&&s.session_code===code))&&['PERSONAL','SCHOOL_DUTY'].includes(input.category)&&input.reason.trim().length>0&&input.reason.trim().length<=1000;
}
export function isExamLeaveRecords(value:unknown):value is ExamLeaveRecord[]{return Array.isArray(value)&&value.every((r:ExamLeaveRecord)=>r&&typeof r.id==='string'&&(r.updated_at===undefined||(typeof r.updated_at==='string'&&Number.isFinite(Date.parse(r.updated_at))))&&(r.teacher_id===undefined||typeof r.teacher_id==='string')&&typeof r.teacher_name==='string'&&typeof r.exam_date==='string'&&Array.isArray(r.session_codes)&&r.session_codes.every(s=>typeof s==='string')&&['PERSONAL','SCHOOL_DUTY'].includes(r.category)&&['PENDING','APPROVED','REJECTED'].includes(r.status)&&typeof r.reason==='string'&&Array.isArray(r.duties)&&r.duties.every(d=>d&&typeof d.session_code==='string'&&typeof d.room_code==='string'));}

export interface ExamPublicLeaveStatus {status:'NEW'|'PENDING'|'APPROVED'|'REJECTED';date:string;previousRejected:boolean}
export function isExamPublicLeaveStatus(value:unknown):value is ExamPublicLeaveStatus {
 if(!value||typeof value!=='object')return false;
 const r=value as ExamPublicLeaveStatus;
 return ['NEW','PENDING','APPROVED','REJECTED'].includes(r.status)&&typeof r.date==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(r.date)&&typeof r.previousRejected==='boolean'&&Object.keys(r).every(k=>['status','date','previousRejected'].includes(k));
}
export function examLeaveFormVisible(status:ExamPublicLeaveStatus|null,staff:boolean):boolean{return staff||status?.status==='NEW'||status?.status==='REJECTED';}
export function examLeaveRetryMessage(name:string,date:string):string{return `Assalamu'alaikum, saya ${name} ingin menindaklanjuti pengajuan izin ujian untuk tanggal ${date} yang masih menunggu persetujuan manajemen.`;}

export interface ExamLeaveWAReceipt extends ExamPublicLeaveStatus {reused:boolean}
export function isExamLeaveWAReceipt(value:unknown):value is ExamLeaveWAReceipt {
 if(!value||typeof value!=='object')return false;const {reused,...status}=value as ExamLeaveWAReceipt;
 return typeof reused==='boolean'&&isExamPublicLeaveStatus(status)&&['PENDING','APPROVED'].includes(status.status);
}

/** Select localized static copy from directory gender, never infer from name. */
export function examLeaveApprovedCopy(gender?:string|null):{confirmation:string;dua:string}{
 const group=gender?.trim().toUpperCase();
 if(group==='IKHWAN')return {confirmation:"Alhamdulillah. Manajemen telah menyetujui pengajuan izin ustadz.",dua:"Semoga Allah senantiasa memudahkan segala urusan ustadz, memberikan kesehatan dan kekuatan, sehingga dapat kembali menjalankan amanah dan bekerja seperti biasa pada hari berikutnya. Aamiin ya Rabbal alamin."};
 if(group==='AKHWAT')return {confirmation:"Alhamdulillah. Manajemen telah menyetujui pengajuan izin ustadzah.",dua:"Semoga Allah senantiasa memudahkan segala urusan ustadzah, memberikan kesehatan dan kekuatan, sehingga dapat kembali menjalankan amanah dan bekerja seperti biasa pada hari berikutnya. Aamiin ya Rabbal alamin."};
 return {confirmation:"Alhamdulillah. Manajemen telah menyetujui pengajuan izin.",dua:"Semoga Allah senantiasa memudahkan segala urusan, memberikan kesehatan dan kekuatan, sehingga dapat kembali menjalankan amanah dan bekerja seperti biasa pada hari berikutnya. Aamiin ya Rabbal alamin."};
}
