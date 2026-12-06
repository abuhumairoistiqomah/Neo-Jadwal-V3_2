export interface ExamAnalyticsTeacher {id:string;name:string;gender:string;active:boolean;original:number;replaced:number;regular:number;badal:number;effective:number;minutes:number;waiting:number;controlling?:number;controlling_minutes?:number}
export interface ExamAnalytics {event_id:string;date:string|null;dates:string[];slots:number;assigned:number;waiting:number;teachers:ExamAnalyticsTeacher[]}
const count=(v:unknown):v is number=>typeof v==='number'&&Number.isSafeInteger(v)&&v>=0;
export function isExamAnalytics(v:unknown,eventId:string,date:string|null):v is ExamAnalytics {
 if(!v||typeof v!=='object')return false;const r=v as ExamAnalytics;
 return r.event_id===eventId&&r.date===date&&Array.isArray(r.dates)&&r.dates.every(d=>typeof d==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(d))&&count(r.slots)&&count(r.assigned)&&count(r.waiting)&&r.slots===r.assigned+r.waiting&&Array.isArray(r.teachers)&&new Set(r.teachers.map(t=>t?.id)).size===r.teachers.length&&r.teachers.every(t=>t&&typeof t.id==='string'&&typeof t.name==='string'&&typeof t.gender==='string'&&typeof t.active==='boolean'&&[t.original,t.replaced,t.regular,t.badal,t.effective,t.waiting].every(count)&&typeof t.minutes==='number'&&Number.isFinite(t.minutes)&&t.minutes>=0&&(t.controlling===undefined||count(t.controlling))&&(t.controlling_minutes===undefined||typeof t.controlling_minutes==='number'&&Number.isFinite(t.controlling_minutes)&&t.controlling_minutes>=0)&&t.effective===t.regular+t.badal&&t.replaced<=t.original)&&r.teachers.reduce((n,t)=>n+t.effective,0)===r.assigned;
}
export type ExamSort='name'|'effective'|'minutes'|'badal'|'original'|'controlling'|'controlling_minutes';
export function sortExamTeachers(rows:ExamAnalyticsTeacher[],sort:ExamSort,descending:boolean,query:string,gender:string){const q=query.trim().toLocaleLowerCase('id-ID');return rows.filter(r=>(!gender||r.gender===gender)&&r.name.toLocaleLowerCase('id-ID').includes(q)).sort((a,b)=>{const x=sort==='name'?a.name.localeCompare(b.name):(a[sort]||0)-(b[sort]||0);return (descending?-x:x)||a.name.localeCompare(b.name)||a.id.localeCompare(b.id);});}
export function examAnalyticsCsv(rows:ExamAnalyticsTeacher[],headers:string[]):string {
 const cell=(x:unknown)=>{let s=String(x??'');if(/^[\s]*[=+\-@\t\r]/.test(s))s="'"+s;return '"'+s.replace(/"/g,'""')+'"';};
 return '\ufeff'+[headers,...rows.map(t=>[t.name,t.gender,t.active?'YES':'NO',t.original,t.replaced,t.regular,t.badal,t.effective,t.minutes,t.waiting,t.controlling||0,t.controlling_minutes||0])].map(r=>r.map(cell).join(',')).join('\r\n');
}
