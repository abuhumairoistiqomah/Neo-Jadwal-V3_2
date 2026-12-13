import type {ExamEditDay,EditableExamSlot} from './examMaintenance';
import {validSessionTime} from './examMaintenance';
import {compareExamSessionCodes,examSessionBase} from './examSessionGroups';
import {sameExamSubjects} from './examEditorSwap';
export type MultiAction={action:'SESSION_SAVE'|'SLOT_SAVE'|'SLOT_SWAP'|'ROOM_CLEAR';data:Record<string,unknown>};
export type MultiCard={code:string;room:string;first:string|null;second:string|null;hasFirst:boolean;hasSecond:boolean;subjects:EditableExamSlot['subjects']};
export type MultiTime={code:string;start:string;end:string};
export const cardKey=(code:string,room:string)=>JSON.stringify([code,room]);
export function multiCodes(period:string[],day:ExamEditDay){const existing=day.sessions.map(s=>s.session_code);const max=Math.max(1,...[...period,...existing].filter(s=>s!=='HR').map(s=>Number(examSessionBase(s).slice(1))).filter(Number.isFinite));return [...(existing.includes('HR')?['HR']:[]),...Array.from({length:max},(_,i)=>`S${i+1}`).flatMap(c=>{const actual=existing.filter(s=>examSessionBase(s)===c);return actual.length?actual:[c];})].sort(compareExamSessionCodes);}
export function multiCard(day:ExamEditDay,code:string,room:string):MultiCard {const a=day.slots.find(s=>s.session_code===code&&s.room_code===room&&(s.supervisor_no||1)===1),b=day.slots.find(s=>s.session_code===code&&s.room_code===room&&s.supervisor_no===2);return {code,room,first:a?.teacher_id??null,second:b?.teacher_id??null,hasFirst:!!a,hasSecond:!!b,subjects:a?.subjects||[]};}
export function cardChanged(a:MultiCard,b:MultiCard){return a.first!==b.first||a.second!==b.second||a.hasFirst!==b.hasFirst||a.hasSecond!==b.hasSecond||!sameExamSubjects(a.subjects,b.subjects);}
/** Normalize only the committed plan; never mutate the user's draft or teacher selections. HR is a separate duty, not a subject-based exam. */
export function committedMultiCard(c:MultiCard):MultiCard {
 const subjects=c.subjects.filter(s=>s.subject.trim()).map(s=>({...s,subject:s.subject.trim()}));
 if(c.code!=='HR'&&!subjects.length)return {...c,subjects,first:null,second:null,hasFirst:false,hasSecond:false};
 return {...c,subjects,hasFirst:c.code==='HR'?c.hasFirst:true};
}
export function clearMultiDraft(c:MultiCard):MultiCard{return {...c,subjects:[]};}
export function isMultiRoomClear(c:MultiCard):boolean{return c.code!=='HR'&&!c.subjects.some(s=>s.subject.trim());}
export function buildMultiPlan(day:ExamEditDay,cards:MultiCard[],times:MultiTime[]):MultiAction[]{
 const result:MultiAction[]=[]; const known=new Set(day.sessions.map(s=>s.session_code));
 for(const t of times){if(!validSessionTime(t.start,t.end))throw Error(`${t.code}: Jam sesi belum valid`);if(known.has(t.code))throw Error(`${t.code}: sesi sudah ada`);result.push({action:'SESSION_SAVE',data:{session_code:t.code,start_time:t.start,end_time:t.end}});known.add(t.code);}
 const changes=cards.map(committedMultiCard).filter(c=>cardChanged(c,multiCard(day,c.code,c.room)));const state=new Map<string,MultiCard>();for(const s of day.slots)state.set(cardKey(s.session_code,s.room_code),multiCard(day,s.session_code,s.room_code));
 // Clear existing rooms first so their teachers can be assigned elsewhere in the same batch.
 for(const c of changes.filter(isMultiRoomClear)){const old=state.get(cardKey(c.code,c.room));if(old?.hasFirst||old?.hasSecond){result.push({action:'ROOM_CLEAR',data:{session_code:c.code,room_code:c.room,subjects:[]}});state.set(cardKey(c.code,c.room),c);}}
 const activeChanges=changes.filter(c=>!isMultiRoomClear(c));
 for(const c of activeChanges){if(!known.has(c.code))throw Error(`${c.code}: isi jam sesi baru`);if(!c.hasFirst||c.subjects.some(s=>s.subject.length>160))throw Error(`${c.code} / ${c.room}: data pengawas atau panjang mapel tidak valid`);if(new Set(c.subjects.map(s=>s.class_id)).size!==c.subjects.length)throw Error(`${c.code} / ${c.room}: kelas duplikat`);if(c.first&&c.first===c.second)throw Error(`${c.code} / ${c.room}: pengawas ganda`);if(!state.has(cardKey(c.code,c.room)))state.set(cardKey(c.code,c.room),multiCard(day,c.code,c.room));}
 const desired=new Map(state);for(const c of activeChanges)desired.set(cardKey(c.code,c.room),c);
 const seen=new Set<string>();for(const c of desired.values())for(const id of [c.first,c.second])if(id){const k=JSON.stringify([c.code,id]);if(seen.has(k))throw Error(`${c.code}: guru memiliki dua penugasan`);seen.add(k);}
 // First resolve existing occupied positions, using the same audited swap RPC as single edit.
 const positions=(c:MultiCard)=>c.hasSecond?[1,2] as const:[1] as const;
 const teacher=(c:MultiCard,p:1|2)=>p===1?c.first:c.second;
 const present=(c:MultiCard,p:1|2)=>p===1?c.hasFirst:c.hasSecond;
 const set=(c:MultiCard,p:1|2,id:string|null)=>p===1?{...c,first:id,hasFirst:true}:{...c,second:id,hasSecond:true};
 function save(c:MultiCard,p:1|2,id:string|null,subjects=c.subjects){result.push({action:'SLOT_SAVE',data:{session_code:c.code,room_code:c.room,supervisor_no:p,teacher_id:id,subjects}});const next=set(c,p,id);if(p===1)next.subjects=subjects;state.set(cardKey(c.code,c.room),next);}
 // Process assignments with no current source first, then swaps. Subject changes are separate from swaps.
 for(let pass=0;pass<=activeChanges.length*2+1;pass++){
  let progress=false;let remaining=0;
  for(const d of activeChanges)for(const p of positions(d)){
   const k=cardKey(d.code,d.room),c=state.get(k)!;const id=teacher(d,p);if(present(c,p)&&teacher(c,p)===id)continue;remaining++;
   if(p===2&&!c.hasFirst)continue;
   let source:MultiCard|undefined;let sp:1|2=1;
   if(id)for(const x of state.values())if(x.code===d.code){if(x.first===id){source=x;sp=1;break;}if(x.second===id){source=x;sp=2;break;}}
   if(!source){save(c,p,id,c.hasFirst?c.subjects:d.subjects);progress=true;continue;}
   if(!present(c,p)||!teacher(c,p)||source.room===c.room||c.code==='HR')continue;
   const old=teacher(c,p)!;
   result.push({action:'SLOT_SWAP',data:{session_code:c.code,room_code:c.room,supervisor_no:p,teacher_id:id,expected_target_teacher_id:old,source_room_code:source.room,source_supervisor_no:sp}});
   state.set(k,set(c,p,id));state.set(cardKey(source.code,source.room),set(source,sp,old));progress=true;
  }
  if(!remaining)break;if(!progress)throw Error('Pertukaran belum dapat diselesaikan. Periksa slot kosong atau posisi dalam ruangan yang sama.');
 }
 for(const d of activeChanges){const c=state.get(cardKey(d.code,d.room))!;if(!c.hasFirst||c.first!==d.first||c.second!==d.second||c.hasSecond!==d.hasSecond)throw Error('Rencana penugasan belum lengkap');if(!sameExamSubjects(c.subjects,d.subjects))save(c,1,c.first,d.subjects);}
 return result;
}
