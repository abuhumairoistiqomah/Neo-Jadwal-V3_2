export type ExamUrgency='IMPORTANT'|'NORMAL'|'FLEXIBLE';
export const urgencyLabels:Record<ExamUrgency,string>={IMPORTANT:'Penting',NORMAL:'Normal',FLEXIBLE:'Longgar'};
export function isExamUrgency(x:unknown):x is ExamUrgency{return x==='IMPORTANT'||x==='NORMAL'||x==='FLEXIBLE';}
export interface ExamCommitteeMember {teacher_id:string;name:string;urgency:ExamUrgency;duty:string;deleted:boolean}
export interface ExamCommitteeData {event_id:string;updated_at:string;teachers:{id:string;name:string}[];members:ExamCommitteeMember[]}
export function isExamCommitteeData(v:unknown,event:string):v is ExamCommitteeData{if(!v||typeof v!=='object')return false;const d=v as ExamCommitteeData;return d.event_id===event&&typeof d.updated_at==='string'&&Number.isFinite(Date.parse(d.updated_at))&&Array.isArray(d.teachers)&&d.teachers.every(x=>x&&typeof x.id==='string'&&typeof x.name==='string')&&Array.isArray(d.members)&&d.members.every(x=>x&&typeof x.teacher_id==='string'&&typeof x.name==='string'&&isExamUrgency(x.urgency)&&typeof x.duty==='string'&&typeof x.deleted==='boolean');}
