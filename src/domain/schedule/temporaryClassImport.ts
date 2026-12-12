import {parseOriScheduleMatrix,resolveScheduleImport,normalizeImportKey,normalizeImportClassKey,type ScheduleImportTeacherMaster,type ScheduleImportClassMaster,type ScheduleImportTeacherAlias} from '../scheduleImport';
import {importDateMatches} from '../datedScheduleImport';
import {normalTemporaryTimings,timeIntervalsOverlap,temporaryDisplayName,type TemporarySlot,type TemporaryGender} from './temporaryClasses';
export type TemporaryImportClass={name:string;gender:TemporaryGender;start:string;end:string;rows:TemporarySlot[]};
const weekdays:Record<string,number>={MONDAY:1,SENIN:1,TUESDAY:2,SELASA:2,WEDNESDAY:3,RABU:3,THURSDAY:4,KAMIS:4,FRIDAY:5,JUMAT:5,"JUM'AT":5,SATURDAY:6,SABTU:6,SUNDAY:7,MINGGU:7};
const txt=(v:unknown)=>String(v??'').trim();
export function parseTemporaryClassImport(matrix:unknown[][],teachers:ScheduleImportTeacherMaster[],existing:ScheduleImportClassMaster[],aliases:ScheduleImportTeacherAlias[]=[],normal=true,manualTeacherMap:Record<string,string>={}){
 const errors:string[]=[],classes=new Map<string,TemporaryImportClass>();const markers=matrix.map((r,i)=>({i,day:weekdays[txt(r[1]).toUpperCase()]})).filter(m=>m.day);
 const dates=new Set<string>();const unresolved=new Set<string>();
 if(!markers.length)errors.push('Blok hari tidak ditemukan pada tab ori.');
 for(const [idx,m] of markers.entries()){
  const date=txt(matrix[m.i]?.[2]);if(!importDateMatches(m.day,date)){errors.push(`C${m.i+1}: tanggal YYYY-MM-DD wajib sesuai nama hari.`);continue;}
  if(dates.has(date)){errors.push(`${date}: blok tanggal duplikat.`);continue;}dates.add(date);
  const block=matrix.slice(m.i,markers[idx+1]?.i??matrix.length);const header=(block[1]||[]).slice(2).map(txt).filter(Boolean);const fake:ScheduleImportClassMaster[]=[];const seen=new Set<string>();
  for(const name of header){const sex=/(?:^|\s)(IKHWAN|AKHWAT)$/i.exec(name)?.[1].toUpperCase() as TemporaryGender|undefined;
   if(!sex){errors.push(`${date}: nama '${name}' harus berakhiran IKHWAN atau AKHWAT.`);continue;}
   if(/[;,/|&+]|\band\b/i.test(name)){errors.push(`${date}: nama kelas '${name}' tidak valid.`);continue;}
   const label=temporaryDisplayName(name,sex),key=normalizeImportClassKey(label);
   if(seen.has(key)){errors.push(`${date}: header kelas '${label}' duplikat.`);continue;}seen.add(key);
   if(existing.some(c=>[c.code,c.display_name].some(v=>normalizeImportClassKey(v)===key))){errors.push(`Nama kelas '${label}' sudah digunakan. Gunakan nama baru (impor ini tidak menimpa kelas lama).`);continue;}
   fake.push({id:key,code:key,display_name:label,gender:sex,is_active:true});
   let c=classes.get(key);if(!c){c={name:label,gender:sex,start:date,end:date,rows:[]};classes.set(key,c);}else{if(date<c.start)c.start=date;if(date>c.end)c.end=date;}
  }
  const parsed=parseOriScheduleMatrix(block);
  const resolution=resolveScheduleImport({parsedRows:parsed.rows,parserIssues:parsed.issues,teachers:teachers.filter(t=>t.is_active!==false),classes:fake,aliases,manualTeacherMap});
  for(const t of resolution.unresolvedTeacherTokens)unresolved.add(t);
  for(const issue of resolution.issues)if(issue.severity==='ERROR')errors.push(`${date} ${issue.sourceCell||''}: ${issue.message}`);
  // Fail instead of silently ignoring non-JP rows with assignments.
  for(const [i,r] of block.entries())if(i>=2&&r.slice(2).some(v=>txt(v)&&!/^[-–—]+$/.test(txt(v))&&txt(v).toLowerCase()!=='kosong')&&!/^[1-6]$/.test(txt(r[0])))errors.push(`${date} baris ${m.i+i+1}: JP harus 1–6 (tanpa JP 0).`);
  for(const r of resolution.rows){const c=classes.get(r.classId||'');if(!c)continue;const ids=r.teachers.map(t=>t.teacherId).filter((id):id is string=>!!id);const time={start_time:r.startTime,end_time:r.endTime};
   if(r.period<1||r.period>6||!/^([01]\d|2[0-3]):[0-5]\d$/.test(time.start_time)||!/^([01]\d|2[0-3]):[0-5]\d$/.test(time.end_time)||time.start_time>=time.end_time){errors.push(`${date} ${r.sourceCell}: JP/jam tidak valid.`);continue;}
   if(!ids.length||ids.length>6||ids.length!==r.teachers.length||new Set(ids).size!==ids.length){errors.push(`${date} ${r.sourceCell}: tim guru harus 1–6 nama aktif dan unik.`);continue;}
   if(normal){const expected=normalTemporaryTimings(c.gender,date)[r.period-1];if(!expected||expected.start_time!==time.start_time||expected.end_time!==time.end_time){errors.push(`${date} ${r.sourceCell}: waktu tidak sama dengan JP normal ${c.gender}; perbaiki jam atau pilih custom.`);continue;}}
   c.rows.push({schedule_date:date,period:r.period,subject:r.canonicalSubject,teacher_ids:ids,...time,room_id:null});
  }
 }
 const output=[...classes.values()].filter(c=>c.rows.length);const flat=output.flatMap(c=>c.rows.map(row=>({c,row})));
 for(let i=0;i<flat.length;i++)for(let j=i+1;j<flat.length;j++){const a=flat[i],b=flat[j];if(a.row.schedule_date!==b.row.schedule_date)continue;const same=a.c===b.c;const overlap=timeIntervalsOverlap(a.row,b.row);if((same&&(overlap||a.row.period===b.row.period))||(!same&&overlap&&a.row.teacher_ids.some(id=>b.row.teacher_ids.includes(id))))errors.push(`${a.row.schedule_date}: bentrok ${a.c.name} JP ${a.row.period} dengan ${b.c.name} JP ${b.row.period}.`);}
 if(!flat.length)errors.push('Tidak ada sesi terisi untuk diimpor.');
 return {classes:output,errors:[...new Set(errors)],dates:[...dates].sort(),unresolved:[...unresolved],sessions:flat.length};
}
