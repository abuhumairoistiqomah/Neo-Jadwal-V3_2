import React,{useState,useRef} from 'react';
import {T,useLanguage} from '../i18n/LanguageProvider';
import type {ExamEvent} from '../domain/examFoundation';
import type {ExamCalendarSession} from '../domain/examSchedule';
import {validSessionTime,type ExamEditDay} from '../domain/examMaintenance';
import {examRoomSplitPreview,examSessionDisplay} from '../domain/examSessionGroups';
import {splitExamSession} from '../infrastructure/repositories/examMaintenanceRepository';
export function ExamSplitSessionPanel({event,day,session,allowed,reviewed,onBusy,onSaved}:{event:ExamEvent;day:ExamEditDay;session:ExamCalendarSession;allowed:boolean;reviewed:boolean;onBusy:(busy:boolean)=>void;onSaved:()=>void}){
 const {t}=useLanguage();const [open,setOpen]=useState(false);const [error,setError]=useState('');const [busy,setBusy]=useState(false);const flight=useRef(false);
 const [times,setTimes]=useState({iStart:(session.group_times?.I.start_time||session.start_time).slice(0,5),iEnd:(session.group_times?.I.end_time||session.end_time).slice(0,5),aStart:(session.group_times?.A.start_time||session.start_time).slice(0,5),aEnd:(session.group_times?.A.end_time||session.end_time).slice(0,5)});
 const [groups,setGroups]=useState<Record<string,'I'|'A'>>({});
 const preview=examRoomSplitPreview(day,session.session_code);const controls=day.controls?.filter(c=>c.session_code===session.session_code)||[];
 const protectedSession=day.protected_sessions?.includes(session.session_code);const schemaReady=day.timing_overlay_schema===1&&Array.isArray(day.controls)&&Array.isArray(day.protected_sessions);
 const valid=schemaReady&&preview.every(r=>r.group)&&controls.every(c=>c.group||groups[c.id])&&validSessionTime(times.iStart,times.iEnd)&&validSessionTime(times.aStart,times.aEnd);
 async function save(){if(!allowed||!valid||flight.current)return;if(!window.confirm(t('Pisahkan sesi ini berdasarkan kelas peserta? Periksa jam, izin dan penugasan sebelum menyimpan.')))return;flight.current=true;setBusy(true);onBusy(true);setError('');try{await splitExamSession(event.id,day.updated_at,session.exam_date,session.session_code,times,groups,reviewed);onSaved();}catch(e){setError(e instanceof Error?e.message:String(e));}finally{flight.current=false;setBusy(false);onBusy(false);}}
 return <section className="rounded-xl border border-sky-200 bg-sky-50 p-3 space-y-3"><button type="button" aria-expanded={open} className="font-semibold text-sky-900 text-left w-full" onClick={()=>setOpen(v=>!v)}><T>{session.group_times?'Edit jam Ikhwan dan Akhwat':'Pisahkan sesi Ikhwan dan Akhwat'}</T> {open?'▴':'▾'}</button>{open&&<>
 <p className="text-sm text-slate-700"><T>Kelompok ruangan mengikuti kelas peserta. Template Excel tetap sama; kedua jam disimpan dalam satu transaksi.</T></p>
 {!schemaReady&&<p role="alert" className="text-red-800 text-sm"><T>Migration split session belum tersedia.</T></p>}
 {protectedSession&&<p role="status" className="text-emerald-800 text-sm"><T>Sesi ini memiliki histori izin atau Badal. Izin dan Badal tetap terhubung ke sesi yang sama.</T></p>}
 {(['I','A'] as const).map(g=>{const prefix=g==='I'?'i':'a';return <div key={g} className="rounded-lg bg-white border p-3 space-y-2"><strong>{g==='I'?'👨':'👩'} {examSessionDisplay(session.session_code+g,t)}</strong><div className="grid grid-cols-2 gap-2">{(['Start','End'] as const).map(k=>{const field=`${prefix}${k}` as keyof typeof times;return <label key={k} className="text-sm"><T>{k==='Start'?'Jam mulai':'Jam selesai'}</T><input className="w-full rounded-lg border p-2" type="time" value={times[field]} disabled={busy||event.status==='FINALIZED'} onChange={e=>setTimes(old=>({...old,[field]:e.target.value}))}/></label>;})}</div><p className="text-xs text-slate-600">{preview.filter(r=>r.group===g).length} {t('Ruangan')} · {preview.filter(r=>r.group===g).reduce((n,r)=>n+r.positions,0)} {t('Slot pengawas')}</p><p className="text-xs break-words">{preview.filter(r=>r.group===g).map(r=>r.room).join(', ')||'—'}</p></div>;})}
 {preview.some(r=>!r.group)&&<p role="alert" className="text-red-800 text-sm"><T>Kelompok kelas campuran atau tidak diketahui:</T> {preview.filter(r=>!r.group).map(r=>r.room).join(', ')}</p>}
 {controls.length>0&&<div className="bg-white border rounded-lg p-3 space-y-2"><strong>Controlling</strong>{controls.map(c=><div key={c.id} className="text-sm"><p>{c.teacher_name} · {c.area}</p>{c.group?<span>{c.group==='I'?'👨 IKHWAN':'👩 AKHWAT'}</span>:<select className="w-full border rounded-lg p-2" value={groups[c.id]||''} disabled={busy} onChange={e=>setGroups(old=>{const next={...old};if(e.target.value==='I'||e.target.value==='A')next[c.id]=e.target.value;else delete next[c.id];return next;})}><option value="">{t('Pilih kelompok controlling')}</option><option value="I">👨 IKHWAN</option><option value="A">👩 AKHWAT</option></select>}</div>)}</div>}
 {error&&<p role="alert" className="text-red-800 text-sm break-words">{error}</p>}
 <button type="button" disabled={!allowed||!valid||busy} onClick={()=>void save()} className="rounded-lg bg-slate-900 text-white px-3 py-2 disabled:opacity-40"><T>Simpan jam Ikhwan dan Akhwat</T></button>
 </>}</section>;
}
