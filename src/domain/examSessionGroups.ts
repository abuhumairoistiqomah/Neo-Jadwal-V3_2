/** Logical session identity is separate from the pupil group. Legacy codes remain shared. */
import {compareExamRoomCodes} from './examRoomOrder';
export type ExamSessionGroup='IKHWAN'|'AKHWAT'|'SHARED';
export const validExamSessionCode=(code:string)=>/^(HR|S[1-9]\d?[IA]?)$/.test(code);
export const examSessionBase=(code:string)=>code.replace(/([IA])$/,'');
export const examSessionGroup=(code:string):ExamSessionGroup=>code.endsWith('I')?'IKHWAN':code.endsWith('A')?'AKHWAT':'SHARED';
export function examSessionDisplay(code:string,translate:(s:string)=>string=s=>s):string {
 if(code==='HR')return translate('Homeroom');
 const group=examSessionGroup(code);return `${translate('Sesi')} ${examSessionBase(code).slice(1)}${group==='SHARED'?'':` ${group}`}`;
}
export const examGroupIcon=(group:ExamSessionGroup)=>group==='IKHWAN'?'👨':group==='AKHWAT'?'👩':'';
export const examTimeOverlap=(a:{start_time:string;end_time:string},b:{start_time:string;end_time:string})=>a.start_time.slice(0,5)<b.end_time.slice(0,5)&&b.start_time.slice(0,5)<a.end_time.slice(0,5);
export function examSessionCompatible(a:{session_code:string;start_time:string;end_time:string},b:{session_code:string;start_time:string;end_time:string}):boolean {
 const ga=examSessionGroup(a.session_code),gb=examSessionGroup(b.session_code);
 if(examSessionBase(a.session_code)===examSessionBase(b.session_code)&&(ga==='SHARED'||gb==='SHARED'))return false;
 return !examTimeOverlap(a,b)||(ga!==gb&&ga!=='SHARED'&&gb!=='SHARED');
}
export const compareExamSessionCodes=(a:string,b:string)=>a==='HR'?b==='HR'?0:-1:b==='HR'?1:Number(examSessionBase(a).slice(1))-Number(examSessionBase(b).slice(1))||a.localeCompare(b);
export function examSessionEditorCodes(existing:string[]){return [...new Set(['HR',...Array.from({length:99},(_,i)=>`S${i+1}`),...['S1','S2','S3'].flatMap(s=>[s+'I',s+'A']),...existing])].filter(c=>c==='HR'||existing.includes(c)||(examSessionGroup(c)==='SHARED'?!existing.some(x=>examSessionBase(x)===c&&x!==c):!existing.includes(examSessionBase(c)))).sort(compareExamSessionCodes);}

/** The room group comes from participating class identities, never from supervisor gender. */
export function examClassSuffix(gender:string|null|undefined,name:string,code:string):'I'|'A'|null {
 const suffix=(v:string):'I'|'A'|null=>{const m=v.trim().toUpperCase().match(/(?:^|\s)(I|IKHWAN|A|AKHWAT)$/);return m?(m[1].startsWith('I')?'I':'A'):null;};
 const groups=[gender==='IKHWAN'?'I':gender==='AKHWAT'?'A':null,suffix(name),suffix(code)].filter(Boolean);
 return groups.length&&new Set(groups).size===1?groups[0] as 'I'|'A':null;
}
export function examRoomSplitPreview(day:import('./examMaintenance').ExamEditDay,code:string){
 const rooms=new Map<string,{group:'I'|'A'|null;positions:number}>();
 for(const slot of day.slots.filter(s=>s.session_code===code)){
  const classes=slot.subjects.map(p=>day.room_classes.find(c=>c.id===p.class_id&&c.room_code===slot.room_code)?.group);
  const group=classes.length&&classes.every(g=>g&&g===classes[0])?classes[0] as 'I'|'A':null;
  const old=rooms.get(slot.room_code);rooms.set(slot.room_code,{group:old&&old.group!==group?null:group,positions:(old?.positions||0)+1});
 }
 return [...rooms].map(([room,data])=>({room,...data})).sort((a,b)=>compareExamRoomCodes(a.room,b.room));
}
