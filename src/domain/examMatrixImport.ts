import {examClassSuffix,examSessionBase,examSessionGroup,examSessionCompatible,examTimeOverlap,validExamSessionCode,examSessionDisplay} from './examSessionGroups';
import type { ExamDraftData, ExamSession } from './examData';
import { validExamDate, type ExamEvent } from './examFoundation';
import { normalizeImportKey, normalizeImportClassKey, type ScheduleImportTeacherMaster, type ScheduleImportClassMaster, type ScheduleImportTeacherAlias } from './scheduleImport';

export interface ExamImportMaster { teachers: ScheduleImportTeacherMaster[]; classes: ScheduleImportClassMaster[]; aliases: ScheduleImportTeacherAlias[] }
export interface MatrixIssue { cell: string; message: string; severity: 'ERROR'|'WARNING' }
export interface MatrixRoom { controlArea?: string; column: number; code: string; classes: string[]; cell: string }
export interface MatrixSession { row: number; code: string; start: string; end: string; assignments: { room: MatrixRoom; raw: string; cell: string }[] }
export interface MatrixDay { id: string; weekday: number; label: string; sessions: MatrixSession[]; rooms: MatrixRoom[] }
export interface ExamMatrix { days: MatrixDay[]; issues: MatrixIssue[] }
export interface MappingNeed { kind: 'teacher'|'class'; token: string; candidates: string[] }
export interface ExamMappings { teacher: Record<string,string>; class: Record<string,string> }
export interface MatrixPreviewRow { dutyKind?: 'CONTROLLING'; cell:string; date:string; session:string; room:string; teacher:string; participants:string[]; raw:string }
// Preserve PostgreSQL microseconds when comparing list and RPC timestamp formats.
export function sameExamRevision(a:string,b:string):boolean {
  const signature=(v:string)=>{const ms=Date.parse(v);const m=/\.(\d+)(?:Z|[+-]\d{2}(?::?\d{2})?)$/i.exec(v);return Number.isFinite(ms)?`${ms}:${(m?.[1]||'').padEnd(6,'0').slice(3,6)}`:'';};
  return Boolean(signature(a)&&signature(a)===signature(b));
}
export interface MatrixResolution { payload:ExamDraftData; issues:MatrixIssue[]; needs:MappingNeed[]; preview:MatrixPreviewRow[] }
const weekdays: Record<string,number>={MONDAY:1,SENIN:1,TUESDAY:2,SELASA:2,WEDNESDAY:3,RABU:3,THURSDAY:4,KAMIS:4,FRIDAY:5,JUMAT:5,SATURDAY:6,SABTU:6,SUNDAY:0,MINGGU:0};
const clean=(x:unknown)=>String(x??'').normalize('NFKC').trim().replace(/\s+/g,' ');
const klass=(x:string)=>normalizeImportClassKey(x);
const teacherKey=(x:string)=>normalizeImportKey(x);
const colName=(n:number):string=>n<26?String.fromCharCode(65+n):colName(Math.floor(n/26)-1)+colName(n%26);
const address=(r:number,c:number)=>`${colName(c)}${r+1}`;
const classList=(x:string)=>x.split(/\s*(?:,|&|;|\.(?=\s*\d+\s))\s*/).map(clean).filter(Boolean);
// Expand compact grade lists/ranges with a shared stream, retaining explicit section/gender.
function expandClassGroup(value:string,room?:MatrixRoom):string[]{
  const text=clean(value).replace(/\bINT\b/gi,'INTER').replace(/(\d)(?=(?:INTER|INT|AE|MQ)\b)/gi,'$1 ').replace(/\bINT\b/gi,'INTER');
  const result:string[]=[],pending:number[]=[];
  const grades=(chunk:string):number[]=>{
    const m=/^(\d{1,2})(?:\s*[-–—]\s*(\d{1,2}))?$/.exec(chunk);
    if(!m)return [];
    const a=+m[1],b=m[2]?+m[2]:a;
    if(a<1||b>12||a>b)throw new Error('Invalid class grade range.');
    return Array.from({length:b-a+1},(_,i)=>a+i);
  };
  for(const chunk of classList(text.replace(/\s+DAN\s+/gi,', '))){
    const bare=grades(chunk);
    if(bare.length){pending.push(...bare);continue;}
    const m=/^(\d{1,2}(?:\s*[-–—]\s*\d{1,2})?)\s+(INTER|AE|MQ)(.*)$/i.exec(chunk);
    if(m&&(pending.length||/[-–—]/.test(m[1]))){
      if(m[3].trim())throw new Error('Use explicit classes for grade ranges with a section or gender.');
      const explicit=pending.map(n=>`${n} ${m[2]}`);
      const gradeTokens=grades(m[1]).map(n=>`${n} ${m[2]}`);
      const range=room&&/[-–—]/.test(m[1])?gradeTokens.filter(token=>headerClassTokens(token,room).length):gradeTokens;
      if(!range.length)throw new Error('Class grade range has no matches in this room header.');
      result.push(...explicit,...range);
      pending.length=0;
    }else{if(pending.length)throw new Error('Missing stream in class grade list.');result.push(chunk);}
  }
  if(pending.length)throw new Error('Missing stream in class grade list.');
  return result;
}
const classLike=(x:string)=>/^0*\d+\s+(?:INTER|AE|MQ)\b/i.test(x);
const localClassKey=(x:string)=>klass(x).replace(/\bint\b/g,'inter').replace(/(\d)(?=(?:inter|ae|mq)\b)/g,'$1 ').replace(/\bi ikhwan$/,'i').replace(/\ba akhwat$/,'a').replace(/\bikhwan$/,'i').replace(/\bakhwat$/,'a');
const errorValue=(s:string)=>/^#(?:REF!|N\/A|VALUE!|DIV\/0!|NAME\?|NUM!|NULL!|SPILL!|CALC!|ERROR!)/i.test(s);
const timeRange=/^(?:(HR|HOMEROOM|S[1-9]\d?(?:[IA]|\s+(?:IKHWAN|AKHWAT))?)\s*[: ]\s*)?(\d{1,2})[.:](\d{2})\s*[-–—]\s*(\d{1,2})[.:](\d{2})$/i;
function time(h:string,m:string){return +h<24&&+m<60?`${h.padStart(2,'0')}:${m}`:'';}

/** Reads quoted TSV from Excel/Sheets, including multiline cells. */
export function examMatrixFromTsv(input:string):unknown[][] {
  if(input.length>2_000_000)throw new Error('TSV exceeds 2 MB character limit.');
  const result:string[][]=[];let row:string[]=[],field='',quoted=false;
  for(let i=0;i<input.length;i++){
    const c=input[i];
    if(quoted){if(c==='"'){if(input[i+1]==='"'){field+='"';i++;}else quoted=false;}else field+=c;}
    else if(c==='"'&&!field)quoted=true;
    else if(c==='\t'){row.push(field);field='';}
    else if(c==='\r'||c==='\n'){if(c==='\r'&&input[i+1]==='\n')i++;row.push(field);result.push(row);row=[];field='';}
    else field+=c;
  }
  if(quoted)throw new Error('Unclosed quote in TSV.');
  row.push(field);result.push(row);return result;
}
export function parseExamMatrix(matrix:unknown[][]):ExamMatrix {
  const days:MatrixDay[]=[],issues:MatrixIssue[]=[];
  const err=(cell:string,message:string)=>issues.push({cell,message,severity:'ERROR'});
  if(matrix.length>3000||matrix.some(r=>r.length>250))return {days,issues:[{cell:'ori',message:'Matrix exceeds 3000 rows or 250 columns.',severity:'ERROR'}]};
  let day:MatrixDay|undefined,dayCol=0,header=false,seq=0;
  for(let r=0;r<matrix.length;r++){
    const row=matrix[r].map(clean);
    const d=row.findIndex(x=>Object.prototype.hasOwnProperty.call(weekdays,x.toUpperCase()));
    if(d>=0&&row.filter(Boolean).length===1){
      if(day&&!header)err(day.id,'Missing room header.');
      dayCol=d;header=false;seq=0;day={id:address(r,d),weekday:weekdays[row[d].toUpperCase()],label:row[d].toUpperCase(),sessions:[],rooms:[]};days.push(day);continue;
    }
    if(!row.some(Boolean))continue;
    if(!day){err(address(r,0),'Content before a recognized day header.');continue;}
    if(!header){
      const cells=row.slice(dayCol+1);
      if(!cells.some(Boolean)){err(address(r,dayCol),'Expected room header after day.');continue;}
      header=true;const codes=new Set<string>();
      for(let c=dayCol+1;c<row.length;c++){
        if(!row[c])continue;
        const m=/^(ROOM\s+\d+|RUANG\s+\d+|[^()]+?)\s*\(([^()]+)\)$/i.exec(row[c]);
        if(!m){err(address(r,c),'Invalid room header; use ROOM 1 (class, class).');continue;}
        const code=clean(m[1]).toUpperCase();
        const control=/^CONTROLLING(?:\s+[1-9]\d*)?$/i.test(code);
        const controlArea=control?clean(m[2]):undefined;
        const classes=control?[]:classList(m[2]);
        if(/^CONTROLLING\b/i.test(code)&&(!control||!controlArea||controlArea.length>120)){err(address(r,c),'Invalid controlling header; use CONTROLLING 1 (area).');continue;}
        if(codes.has(code)||code.length>80||(!control&&!classes.length)){err(address(r,c),'Duplicate/invalid room header.');continue;}
        codes.add(code);day.rooms.push({column:c,code,classes,cell:address(r,c),controlArea});
      }
      if(!day.rooms.length)err(address(r,dayCol),'No room headers.');continue;
    }
    const rawTime=row[dayCol]||'';const occupied=row.slice(dayCol+1).some(Boolean);
    // Original ori has numbered empty spacer rows in the preceding column.
    if(!rawTime&&!occupied)continue;
    const m=timeRange.exec(rawTime);
    if(!m){err(address(r,dayCol),'Invalid or missing session time.');continue;}
    const start=time(m[2],m[3]),end=time(m[4],m[5]);
    if(!start||!end||start>=end){err(address(r,dayCol),'Invalid session time range.');continue;}
    const prefix=m[1]?.toUpperCase().replace(/\s+IKHWAN$/,'I').replace(/\s+AKHWAT$/,'A'); const code=prefix==='HR'||prefix==='HOMEROOM'?'HR':prefix||`S${++seq}`;
    if(code!=='HR')seq=Math.max(seq,Number(examSessionBase(code).slice(1)));
    if(!validExamSessionCode(code)){err(address(r,dayCol),'Session code exceeds S99.');continue;}
    const assignments:MatrixSession['assignments']=[];
    for(let c=dayCol+1;c<row.length;c++){
      if(!row[c])continue;
      const room=day.rooms.find(x=>x.column===c);
      if(!room){err(address(r,c),'Assignment has no room header.');continue;}
      if(errorValue(row[c])){err(address(r,c),'Spreadsheet formula error.');continue;}
      assignments.push({room,raw:row[c],cell:address(r,c)});
    }
    // Retain explicit session time even if no room assignment, on exam days only.
    day.sessions.push({row:r,code,start,end,assignments});
  }
  if(day&&!header)err(day.id,'Missing room header.');
  if(!days.length)err('ori','No recognized day blocks.');
  for(const d of days)if(!d.sessions.some(s=>s.assignments.length))d.sessions=[];
  if(!days.some(d=>d.sessions.length))err('ori','No exam assignments found.');
  return {days,issues};
}
/** Edit an existing source cell in memory, never silently discard a failed row. */
export function examMatrixCellIndex(cell:string):{row:number;column:number}|null{
  const m=/^([A-Z]{1,3})([1-9]\d{0,3})$/i.exec(cell.trim());if(!m)return null;
  let col=0;for(const c of m[1].toUpperCase())col=col*26+c.charCodeAt(0)-64;
  const row=Number(m[2])-1,column=col-1;
  return row<3000&&column<250?{row,column}:null;
}
export function correctExamMatrixCell(rows:unknown[][],cell:string,value:string):unknown[][]{
  const pos=examMatrixCellIndex(cell);
  if(!pos||pos.row>=rows.length||pos.column>=rows[pos.row].length)throw new Error('Cell outside imported matrix.');
  return rows.map((r,i)=>i===pos.row?r.map((v,j)=>j===pos.column?value:v):r);
}
export function matchingExamDates(event:Pick<ExamEvent,'date_start'|'date_end'>,weekday:number):string[]{
  if(!validExamDate(event.date_start)||!validExamDate(event.date_end)||event.date_start>event.date_end)return [];
  const start=new Date(`${event.date_start}T00:00:00Z`),end=new Date(`${event.date_end}T00:00:00Z`),dates:string[]=[];
  if((+end-+start)/86400000>366)return [];
  for(let t=+start;t<=+end;t+=86400000){const d=new Date(t);if(d.getUTCDay()===weekday)dates.push(d.toISOString().slice(0,10));}return dates;
}
/** Resolve a class shorthand only against the current day/room header.
 * A grade+stream selector deliberately includes all matching sections in that room.
 * More specific incomplete identifiers must have a unique match.
 */
function headerClassTokens(token:string,room:MatrixRoom):string[]{
  const key=localClassKey(token);
  const exact=room.classes.filter(h=>localClassKey(h)===key);
  if(exact.length)return exact.slice(0,1);
  if(!/^\d+ (?:inter|ae|mq)(?: \d+)?$/i.test(key))return [];
  const matches=room.classes.filter(h=>localClassKey(h).startsWith(`${key} `));
  if(matches.length>1&&!/^\d+ (?:inter|ae|mq)$/i.test(key))throw new Error(`Ambiguous class shorthand in ${room.code}: ${token}; use the full header class.`);
  return matches;
}
function decodeCell(raw:string,room:MatrixRoom,knownClass:(s:string)=>boolean,knownTeacher:(s:string)=>boolean){
  if(raw.length>2000||errorValue(raw)||/^(?:WAITING|TBD|BELUM TERISI|[-–—]+)$/i.test(raw))throw new Error('Invalid assignment text.');
  // TEMATIK is a subject qualifier, not a class list or a teacher.
  const text=raw.replace(/\(\s*TEMATIK\s*\)/gi,'⟦TEMATIK⟧');
  const groups=[...text.matchAll(/([^()]*?)\(([^()]*)\)/g)];
  let body=text,teacher='',inferred=false;
  const isClassGroup=(s:string)=>expandClassGroup(s).some(x=>classLike(x)||knownClass(x));
  const last=groups[groups.length-1];
  if(last&&last.index!==undefined&&last.index+last[0].length===text.length&&!isClassGroup(last[2])){
    teacher=clean(last[2]); if(!teacher)throw new Error('Empty supervisor parentheses.');
    body=text.slice(0,last.index+last[1].length).trim();
  }
  if(/^(WAITING|BELUM TERISI|TBD)$/i.test(teacher))teacher='';
  const pairs:{token:string;subject:string}[]=[];
  const explicit=[...body.matchAll(/([^()]+)\(([^()]+)\)/g)];
  if(explicit.length){let consumed=0;
    for(const m of explicit){if(m.index!==consumed)throw new Error('Ambiguous parentheses in subject/class groups.');consumed+=m[0].length;
      const subject=clean(m[1]).replace(/^,\s*/, '').replace(/⟦TEMATIK⟧/g,'(TEMATIK)');const tokens=expandClassGroup(m[2],room);
      if(!subject||!tokens.length||!tokens.every(x=>classLike(x)||knownClass(x)))throw new Error('Invalid explicit class group.');
      for(const token of tokens)pairs.push({token,subject});
    }
    const tail=body.slice(consumed).trim();
    // Legacy matrices sometimes omit the final supervisor parentheses.
    // Accept only recognized supervisor names (including known aliases), not arbitrary leftover text.
    if(tail){
      if(!teacher&&knownTeacher(tail))teacher=tail;
      else if(teacher&&/^,\s*[^(),]+$/.test(tail)){
        // One trailing implicit subject can target only the remaining header classes.
        const used=new Set(pairs.flatMap(p=>headerClassTokens(p.token,room)).map(localClassKey));
        if(pairs.some(p=>!headerClassTokens(p.token,room).length))throw new Error('Cannot infer remaining classes from unmatched class groups.');
        const rest=room.classes.filter(c=>!used.has(localClassKey(c)));
        if(!rest.length)throw new Error('Implicit subject has no remaining header classes.');
        for(const token of rest)pairs.push({token,subject:clean(tail.replace(/^,\s*/, '')).replace(/⟦TEMATIK⟧/g,'(TEMATIK)')});
        inferred=true;
      }else throw new Error('Mixed implicit and explicit subjects or unrecognized trailing supervisor; use supervisor parentheses.');
    }
  }else{
    if(/[()]/.test(body)||!body)throw new Error('Missing subject or unbalanced parentheses.');
    for(const token of room.classes)pairs.push({token,subject:body.replace(/⟦TEMATIK⟧/g,'(TEMATIK)')});
  }
  if(pairs.some(p=>!p.subject||p.subject.length>160||errorValue(p.subject)))throw new Error('Invalid subject.');
  return {teacher,pairs,inferred};
}
/** Prefer exact known names (including academic degree commas), then explicit separators. */
export function splitExamSupervisors(raw:string,known:(token:string)=>boolean):string[]{
 const value=clean(raw); const waiting=(x:string)=>/^(WAITING|TBD|BELUM TERISI)$/i.test(x);
 if(!value||waiting(value))return [''];
 if(known(value))return [value];
 const explicit=/[;&]/.test(value); let parts=explicit?value.split(/[;&]/).map(clean):value.split(',').map(clean);
 // A name followed by a recognizable academic title is a single unresolved name.
 if(!explicit&&parts.length===2&&/^(?:[A-Z]\.?[A-Za-z]{1,5}\.?)(?:\s*[A-Za-z]{1,5}\.?){0,2}$/.test(parts[1])&&/\./.test(parts[1])&&!known(parts[1]))parts=[value];
 if(!explicit&&parts.length>2){const splits=parts.slice(1).map((_,i)=>[parts.slice(0,i+1).join(', '),parts.slice(i+1).join(', ')]).filter(pair=>pair.every(known));if(splits.length===1)parts=splits[0];}
 if(parts.length>2||parts.some(x=>!x))throw new Error('Use at most two supervisor aliases, separated by comma or semicolon. Use semicolon for names containing commas.');
 return parts.map(x=>waiting(x)?'':x);
}
export function resolveExamMatrix(matrix:ExamMatrix,event:ExamEvent,dates:Record<string,string>,master:ExamImportMaster,mappings:ExamMappings):MatrixResolution {
  const controlling:NonNullable<ExamDraftData['controlling']>=[];
  const payload:ExamDraftData={split_session_schema:1,supervisor_schema:2,sessions:[],rooms:[],room_classes:[],slots:[],subjects:[],controlling};
  const issues=[...matrix.issues],needs=new Map<string,MappingNeed>(),preview:MatrixPreviewRow[]=[];
  const err=(cell:string,message:string)=>issues.push({cell,message,severity:'ERROR'});
  const teachers=master.teachers.filter(x=>x.is_active===true),classes=master.classes.filter(x=>x.is_active===true);
  const teacherIndex=new Map<string,Set<string>>(),classIndex=new Map<string,Set<string>>();
  function add(index:Map<string,Set<string>>,key:string,id:string){if(key){const set=index.get(key)||new Set<string>();set.add(id);index.set(key,set);}}
  for(const t of teachers)for(const n of [t.full_name,t.short_name,t.legacy_name])if(n)add(teacherIndex,teacherKey(n),t.id);
  const activeTeachers=new Set(teachers.map(t=>t.id));
  for(const a of master.aliases)if(activeTeachers.has(a.teacher_id))add(teacherIndex,teacherKey(a.alias),a.teacher_id);
  for(const c of classes)for(const n of [c.code,c.display_name])add(classIndex,klass(n),c.id);
  const activeClasses=new Set(classes.map(c=>c.id));
  function resolve(kind:'teacher'|'class',token:string,cell:string):string|null{
    const key=kind==='teacher'?teacherKey(token):klass(token),index=kind==='teacher'?teacherIndex:classIndex,valid=kind==='teacher'?activeTeachers:activeClasses;
    const manual=Object.prototype.hasOwnProperty.call(mappings[kind],key)?mappings[kind][key]:undefined;
    if(manual&&valid.has(manual))return manual;
    const candidates=[...(index.get(key)||[])];
    if(candidates.length===1)return candidates[0];
    needs.set(`${kind}:${key}`,{kind,token,candidates});err(cell,`${kind==='teacher'?'Supervisor':'Class'} mapping required: ${token}`);return null;
  }
  const knownClass=(s:string)=>classIndex.has(klass(s))||Object.prototype.hasOwnProperty.call(mappings.class,klass(s));
  const dayDates=new Set<string>(),roomCodes=new Set<string>(),roomClasses=new Set<string>(),teacherSlots=new Map<string,string>(),sessionKeys=new Set<string>(),classSubjects=new Map<string,{subject:string;cell:string}>();
  for(const day of matrix.days.filter(d=>d.sessions.length)){
    const choices=matchingExamDates(event,day.weekday),date=dates[day.id]|| (choices.length===1?choices[0]:'');
    if(!choices.includes(date)){err(day.id,'Choose an actual date within the exam period matching this weekday.');continue;}
    if(dayDates.has(date)){err(day.id,'Duplicate day/date block.');continue;}dayDates.add(date);
    const roomIds=new Map<string,Set<string>>();
    for(const room of day.rooms){
      if(room.controlArea)continue;
      if(!roomCodes.has(room.code)){roomCodes.add(room.code);payload.rooms.push({room_code:room.code,physical_room_id:null});}
      const ids=new Set<string>();roomIds.set(room.code,ids);
      for(const token of room.classes){const id=resolve('class',token,room.cell);if(!id)continue;ids.add(id);const key=JSON.stringify([room.code,id]);if(!roomClasses.has(key)){roomClasses.add(key);payload.room_classes.push({room_code:room.code,class_id:id});}}
    }
    for(const s of day.sessions){
      const key=JSON.stringify([date,s.code]);
      if(sessionKeys.has(key)){err(day.id,`Duplicate session ${s.code}.`);continue;}sessionKeys.add(key);
      if(payload.sessions.some(x=>x.exam_date===date&&!examSessionCompatible(x,{session_code:s.code,start_time:s.start,end_time:s.end})))err(day.id,`Overlapping or mixed shared/split session ${s.code}.`);
      const session:ExamSession={exam_date:date,session_code:s.code,start_time:s.start,end_time:s.end};payload.sessions.push(session);
      for(const a of s.assignments){
        try{
          if(a.room.controlArea){
            const m=/^CONTROLLING\s*\(([^()]+)\)$/i.exec(a.raw);
            const value=m?clean(m[1]):clean(a.raw);
            if(!value||value.length>400||/[()]/.test(value)||/^CONTROLLING$/i.test(value))throw new Error('Controlling requires teacher names or CONTROLLING (teacher).');
            const known=(token:string)=>teacherIndex.has(teacherKey(token))||Boolean(mappings.teacher[teacherKey(token)]);
            const tokens=splitExamSupervisors(value,known);
            if(tokens.some(t=>!t||/^[-–—]+$/.test(t)))throw new Error('Controlling requires assigned teachers; blank means no duty.');
            const names:string[]=[];
            for(const token of tokens){
              const id=resolve('teacher',token,a.cell);
              if(id){const k=JSON.stringify([date,s.code,id]);if(teacherSlots.has(k))err(a.cell,`Teacher double-booked (controlling): ${token} — ${teacherSlots.get(k)} & ${a.cell}`);else teacherSlots.set(k,a.cell);controlling.push({exam_date:date,session_code:s.code,teacher_id:id,area:a.room.controlArea});}
              names.push(id?(teachers.find(t=>t.id===id)?.full_name||token):`? ${token}`);
            }
            preview.push({cell:a.cell,date,session:`${examSessionDisplay(s.code)} · ${s.start}–${s.end}`,room:`${a.room.code} — ${a.room.controlArea}`,teacher:names.join(' + '),participants:[],raw:a.raw,dutyKind:'CONTROLLING'});
            continue;
          }
          const knownTeacher=(token:string)=>teacherIndex.has(teacherKey(token))||Object.prototype.hasOwnProperty.call(mappings.teacher,teacherKey(token));
          const parsed=decodeCell(a.raw,a.room,knownClass,knownTeacher);
          if(parsed.inferred)issues.push({cell:a.cell,severity:'WARNING',message:'Implicit subject assigned to remaining header classes; review preview.'});
          const tokens=splitExamSupervisors(parsed.teacher,knownTeacher);
          const sk={exam_date:date,session_code:s.code,room_code:a.room.code};
          const names:string[]=[];
          for(const [i,token] of tokens.entries()){
            const id=token?resolve('teacher',token,a.cell):null;
            if(id){const k=JSON.stringify([date,s.code,id]);if(teacherSlots.has(k))err(a.cell,`Supervisor double-booked: ${token} — ${teacherSlots.get(k)} & ${a.cell}`);else teacherSlots.set(k,a.cell);}
            payload.slots.push({...sk,teacher_id:id,supervisor_no:i===0?1:2});
            names.push(id?(teachers.find(t=>t.id===id)?.full_name||token):token?`? ${token}`:'WAITING');
          }
          const local=new Set<string>();const participants:string[]=[];
          for(const p of parsed.pairs.flatMap(p=>{
            const localTokens=headerClassTokens(p.token,a.room);
            if(localTokens.length)return localTokens.map(token=>({...p,token}));
            // A recognized master class/explicit mapping may still refer to a header ID.
            // Never create global manual mappings for unmatched grade/stream shorthand.
            if(/^\d+ (?:inter|ae|mq)(?: \d+)?$/i.test(klass(p.token))&&!knownClass(p.token)){
              err(a.cell,`Class not in this room header: ${p.token}`);return [];
            }
            return [p];
          })){
            const cid=resolve('class',p.token,a.cell);const className=cid?classes.find(c=>c.id===cid)?.display_name||p.token:p.token;participants.push(`${className} — ${p.subject}`);
            if(!cid)continue;
            if(examSessionGroup(s.code)!=='SHARED'&&!classes.some(c=>c.id===cid&&examClassSuffix(c.gender,c.display_name,c.code)===s.code.slice(-1))){err(a.cell,`Class gender must match ${examSessionGroup(s.code)}: ${className}`);continue;}
            if(!roomIds.get(a.room.code)?.has(cid)){err(a.cell,`Class not in this room header: ${p.token}`);continue;}
            if(local.has(cid)){err(a.cell,`Class listed twice in the same room/session: ${p.token}`);continue;}local.add(cid);
            const subject=p.subject.trim(),k=JSON.stringify([date,s.code,cid]);const previous=classSubjects.get(k);
            if(previous&&previous.subject.toLowerCase()!==subject.toLowerCase())err(a.cell,`Different subjects for split class: ${p.token} — ${previous.cell}: ${previous.subject} vs ${a.cell}: ${subject}`);
            if(!previous)classSubjects.set(k,{subject,cell:a.cell});payload.subjects.push({...sk,class_id:cid,subject});
          }
          preview.push({cell:a.cell,date,session:`${examSessionDisplay(s.code)} · ${s.start}–${s.end}`,room:a.room.code,teacher:names.join(' + '),participants,raw:a.raw});
        }catch(e){err(a.cell,e instanceof Error?e.message:String(e));}
      }
    }
  }
  const timed=new Map(payload.sessions.map(s=>[JSON.stringify([s.exam_date,s.session_code]),s]));
  const duties=[...payload.slots.map(x=>({...x,room:x.room_code})),...controlling.map(x=>({...x,room:''}))];
  const prior=new Map<string,typeof duties>();
  for(const duty of duties){
    const session=timed.get(JSON.stringify([duty.exam_date,duty.session_code]));if(!session)continue;
    const keys=[...(duty.teacher_id?[`teacher:${duty.teacher_id}`]:[]),...(duty.room?[`room:${duty.room}`]:[])];
    for(const identity of keys){const key=JSON.stringify([duty.exam_date,identity]);const old=prior.get(key)||[];
      for(const other of old){if(other.session_code===duty.session_code)continue;const otherTime=timed.get(JSON.stringify([other.exam_date,other.session_code]));if(otherTime&&examTimeOverlap(session,otherTime)){const row=preview.find(r=>r.date===duty.exam_date&&r.session.startsWith(examSessionDisplay(duty.session_code)+' ·')&&(duty.room?r.room===duty.room:r.dutyKind==='CONTROLLING'));err(row?.cell||duty.exam_date,`Overlapping duties: ${other.session_code} / ${duty.session_code} (${identity.startsWith('room:')?duty.room:teachers.find(t=>t.id===duty.teacher_id)?.full_name||duty.teacher_id}).`);break;}}
      old.push(duty);prior.set(key,old);
    }
  }
  if(!payload.slots.some(s=>s.session_code!=='HR'))err('ori','No resolved exam slots.');
  if(payload.sessions.length>500||payload.rooms.length>200||payload.room_classes.length>3000||payload.slots.length>10000||payload.subjects.length>30000||controlling.length>10000||new TextEncoder().encode(JSON.stringify(payload)).length>3_800_000)err('ori','Payload exceeds draft RPC limits.');
  if(event.status==='FINALIZED')err('event','Finalized events cannot be imported.');
  if(payload.slots.some(s=>s.teacher_id===null)&&!issues.some(i=>i.severity==='ERROR'))issues.push({cell:'ori',severity:'WARNING',message:'Unassigned supervisors will remain WAITING.'});
  return {payload,issues,needs:[...needs.values()],preview};
}
