import { parseOriScheduleMatrix, normalizeImportClassKey, normalizeImportKey, type ResolvedScheduleImportRow, type ImportIssue, type ScheduleImportClassMaster } from './scheduleImport';
import { validExamDate } from './examFoundation';
import {classAvailableOn,isTemporaryClass} from './schedule/temporaryClasses';

/** The template permits an explicit date per weekday block, never a weekly write. */
export function importDateMatches(day: number, date: string): boolean {
  return validExamDate(date) && (new Date(`${date}T00:00:00Z`).getUTCDay() || 7) === day;
}

/** Clipboard TSV supports quoted multiline cells and doubled quotes (Google Sheets/Excel). */
export function parseDatedTsv(input: string): string[][] {
  const rows: string[][] = []; let row: string[] = [], cell = '', quoted = false;
  for(let i=0;i<input.length;i++) {
    const c=input[i];
    if(c==='"'&&quoted&&input[i+1]==='"'){cell+='"';i++;continue;}
    if(c==='"'&&(quoted||cell==='')){quoted=!quoted;continue;}
    if(!quoted&&(c==='\t'||c==='\r'||c==='\n')){
      row.push(cell);cell='';if(c==='\t')continue;
      if(c==='\r'&&input[i+1]==='\n')i++;rows.push(row);row=[];continue;
    }
    cell+=c;
  }
  if(quoted)throw new Error('Kutipan clipboard belum lengkap.');
  if(cell||row.length){row.push(cell);rows.push(row);}return rows;
}

export const importDayLabels: Record<number,string>={1:'Senin',2:'Selasa',3:'Rabu',4:'Kamis',5:'Jumat',6:'Sabtu',7:'Minggu'};
export function datedImportIssues(rows: ResolvedScheduleImportRow[], dates: Record<number,string>, classes: ScheduleImportClassMaster[] = []): ImportIssue[] {
  const issues: ImportIssue[]=[];
  const report=(row:ResolvedScheduleImportRow,code:string,message:string)=>issues.push({severity:'ERROR',code,message,sourceCell:row.sourceCell});
  for(const row of rows){
    if(!importDateMatches(row.dayOfWeek,dates[row.dayOfWeek]||''))report(row,'DATE_MISMATCH',`Tanggal ${row.dayName} tidak sesuai.`);
    const cls=classes.find(c=>c.id===row.classId);if(cls&&!classAvailableOn(cls,dates[row.dayOfWeek]||''))report(row,'CLASS_OUTSIDE_ACTIVE_DATES',`${row.classDisplayName} tidak aktif pada tanggal yang dipilih.`);
    if(cls&&isTemporaryClass(cls)&&row.period===0)report(row,'TEMPORARY_CLASS_NO_JP0',`${row.classDisplayName}: kelas sementara dimulai dari JP 1, tanpa Homeroom.`);
    if(!row.teachers.length||row.teachers.length>6||new Set(row.teachers.map(t=>t.teacherId||normalizeImportKey(t.token))).size!==row.teachers.length)report(row,'INVALID_TEAM','Tim guru harus terdiri dari 1–6 guru berbeda. Untuk mengosongkan slot, hapus isi sel atau gunakan tanda -.');
    if(!/^([01]\d|2[0-3]):[0-5]\d$/.test(row.startTime)||!/^([01]\d|2[0-3]):[0-5]\d$/.test(row.endTime)||row.startTime>=row.endTime)report(row,'INVALID_TIME','Rentang waktu tidak valid.');
  }
  for(let i=0;i<rows.length;i++)for(let j=i+1;j<rows.length;j++){
    const a=rows[i],b=rows[j];
    if(a.dayOfWeek!==b.dayOfWeek||a.startTime>=b.endTime||b.startTime>=a.endTime)continue;
    const shared=a.combinedGroupKey&&a.combinedGroupKey===b.combinedGroupKey;
    const sameClass=(a.classId&&a.classId===b.classId)||normalizeImportClassKey(a.className)===normalizeImportClassKey(b.className);
    if(sameClass||(!shared&&a.teachers.some(t=>t.teacherId&&b.teachers.some(u=>u.teacherId===t.teacherId))))report(b,'OVERLAP',`Bentrok interval dengan ${a.sourceCell} (${a.classDisplayName}).`);
  }
  return issues;
}
export function buildDatedImportRows(rows:ResolvedScheduleImportRow[],dates:Record<number,string>){
  return rows.map(r=>({schedule_date:dates[r.dayOfWeek],class_id:r.classId,period:r.period,start_time:r.startTime,end_time:r.endTime,subject:r.canonicalSubject,is_combined:r.isCombined,teacher_ids:r.teachers.map(t=>t.teacherId),source_cell:r.sourceCell}));
}
export type DatedRoomSlot = {schedule_date:string;class_id:string;period:number};
/** Room-only edits use the same explicit class/date/JP boundary as publish. */
export function datedRoomSlots(rows:ResolvedScheduleImportRow[], dates:Record<number,string>, clear:DatedRoomSlot[]):DatedRoomSlot[]{
  const unique=new Map<string,DatedRoomSlot>();
  for(const r of [...buildDatedImportRows(rows,dates),...clear]){
    if(!r.class_id||!r.schedule_date||!Number.isInteger(r.period)||r.period<0||r.period>6)throw new Error('Cakupan ruangan tidak valid.');
    const slot={schedule_date:r.schedule_date,class_id:r.class_id,period:r.period};
    unique.set(`${slot.schedule_date}|${slot.class_id}|${slot.period}`,slot);
  }
  return [...unique.values()];
}
export {parseOriScheduleMatrix};

/** A selected header defines the explicit class scope, even for entirely blank classes.
 * No date selected = no write. Explicit JP rows are required for partial mode. */
export function datedMatrixScope(matrix: unknown[][], dates: Record<number,string>, classes: ScheduleImportClassMaster[], rows: ResolvedScheduleImportRow[], mode: 'day'|'matrix'|'filled') {
  const clear: {schedule_date:string;class_id:string;period:number}[]=[];
  const issues: ImportIssue[]=[];
  const days: Record<string,number>={MONDAY:1,SENIN:1,TUESDAY:2,SELASA:2,WEDNESDAY:3,RABU:3,THURSDAY:4,KAMIS:4,FRIDAY:5,JUMAT:5,"JUM'AT":5,SATURDAY:6,SABTU:6,SUNDAY:7,MINGGU:7};
  const markers=matrix.map((r,i)=>({i,day:days[String(r?.[1]??'').trim().toUpperCase()]})).filter(m=>m.day);
  const occupied=new Set(rows.map(r=>`${r.dayOfWeek}|${r.classId}|${r.period}`));
  const seen=new Set<string>();
  if(mode==='filled')return {clear,issues,days:markers.map(m=>m.day)};
  for(const [index,m] of markers.entries()){
    if(!dates[m.day])continue;
    if(!importDateMatches(m.day,dates[m.day])){issues.push({severity:'ERROR',code:'DATE_MISMATCH',message:`Tanggal ${importDayLabels[m.day]} tidak sesuai.`});continue;}
    const periods=new Set<number>();
    for(let i=m.i+2;i<(markers[index+1]?.i??matrix.length);i++){
      const v=String(matrix[i]?.[0]??'').trim();if(/^[0-6]$/.test(v))periods.add(Number(v));
    }
    // Require real JP rows so accidental blank headers never cancel a day.
    if(!periods.size)continue;
    const scope=mode==='day'?[1,2,3,4,5,6,...(periods.has(0)?[0]:[])]:[...periods];
    for(const cell of (matrix[m.i+1]||[]).slice(2)){
      const name=String(cell??'').trim();if(!name||name==='-')continue;
      const key=normalizeImportClassKey(name);
      const matches=classes.filter(c=>classAvailableOn(c,dates[m.day])&&[c.code,c.display_name].some(x=>normalizeImportClassKey(x)===key));
      if(matches.length!==1){issues.push({severity:'ERROR',code:'UNKNOWN_CLASS_SCOPE',message:`Header kelas '${name}' tidak dapat dipetakan secara unik.`});continue;}
      for(const period of scope){const k=`${m.day}|${matches[0].id}|${period}`;if(seen.has(k)||occupied.has(k))continue;seen.add(k);clear.push({schedule_date:dates[m.day],class_id:matches[0].id,period});}
    }
  }
  return {clear,issues,days:markers.map(m=>m.day)};
}
