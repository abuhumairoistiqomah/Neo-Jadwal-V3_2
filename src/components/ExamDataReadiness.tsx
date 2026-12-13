import {formatExamDate} from '../domain/examDateDisplay';
import React,{useEffect,useMemo,useState} from 'react';
import {publishExam} from '../infrastructure/repositories/examScheduleRepository';
import {EXAM_CONTEXT_CHANGED} from '../domain/examSchedule';
import {ExamMultiEditor} from './ExamMultiEditor';
import { ExamScheduleEditor } from './ExamScheduleEditor';
import { ExamMatrixImporter } from './ExamMatrixImporter';
import { sameExamRevision } from '../domain/examMatrixImport';
import { T, useLanguage } from '../i18n/LanguageProvider';
import { ExamDataRepository,ExamFoundationRepository } from '../infrastructure/repositories/examFoundationRepository';
import type { ExamEvent } from '../domain/examFoundation';
import type { ExamDataSummary } from '../domain/examData';
/** Only mounted on exam-import; no requests in regular startup or on other pages. */
export function ExamDataReadiness(){
  const {t,language}=useLanguage();
  const eventsRepo=useMemo(()=>new ExamFoundationRepository(),[]);
  const dataRepo=useMemo(()=>new ExamDataRepository(),[]);
  const [events,setEvents]=useState<ExamEvent[]>([]);
  const [eventId,setEventId]=useState('');
  const [importBusy,setImportBusy]=useState(false);
  const [editMode,setEditMode]=useState(false);
  const [multiMode,setMultiMode]=useState(false);
  const [multiDate,setMultiDate]=useState('');
  const [reviewed,setReviewed]=useState(false);
  const [publishBusy,setPublishBusy]=useState(false);
  const [publishError,setPublishError]=useState('');
  const [notice,setNotice]=useState(false);
  const [publishedNotice,setPublishedNotice]=useState(false);
  const [revision,setRevision]=useState(0);
  const [loadedRevision,setLoadedRevision]=useState(-1);
  const [eventError,setEventError]=useState('');
  const [summaryError,setSummaryError]=useState('');
  const [summary,setSummary]=useState<ExamDataSummary|null>(null);
  const [summaryRevision,setSummaryRevision]=useState(-1);
  useEffect(()=>{let live=true;setEventError('');setEvents([]);setSummary(null);
    void eventsRepo.listEvents().then(rows=>{if(live){setEvents(rows);setEventId(prev=>rows.slice(0,100).some(r=>r.id===prev)?prev:(rows[0]?.id||''));}}).catch(e=>{if(live)setEventError(e instanceof Error?e.message:String(e));}).finally(()=>{if(live)setLoadedRevision(revision);});
    return()=>{live=false;};
  },[eventsRepo,revision]);
  const ready=loadedRevision===revision&&!eventError;
  const selected=ready&&events.some(e=>e.id===eventId)?eventId:'';
  useEffect(()=>{let live=true;setSummary(null);setSummaryError('');setSummaryRevision(-1);
    if(selected)void dataRepo.summary(selected).then(data=>{if(live){setSummary(data);setSummaryRevision(revision);}}).catch(e=>{if(live)setSummaryError(e instanceof Error?e.message:String(e));});
    return()=>{live=false;};
  },[dataRepo,selected,revision]);
  const current=summary?.event_id===selected&&summaryRevision===revision?summary:null;
  const selectedEvent=events.find(e=>e.id===selected);
  const sameVersion=Boolean(current&&selectedEvent&&sameExamRevision(current.updated_at,selectedEvent.updated_at));
  useEffect(()=>{setReviewed(false);setPublishError('');},[selected,current?.updated_at]);
  async function publish(){if(!current||!selectedEvent||!sameVersion||!reviewed||publishBusy||importBusy||current.status!=='DRAFT'||!current.exam_slots)return; if(!window.confirm(t('Publikasikan jadwal ujian? Jadwal dapat dilihat semua pengguna.')))return;setPublishBusy(true);setPublishError('');try{await publishExam(selected,current.updated_at,reviewed);setReviewed(false);setNotice(false);setPublishedNotice(true);setRevision(v=>v+1);window.dispatchEvent(new Event(EXAM_CONTEXT_CHANGED));}catch(e){setPublishError(e instanceof Error?e.message:String(e));}finally{setPublishBusy(false);}}
  const cards=current?([['Sesi terdaftar',current.sessions],['Ruang terdaftar',current.rooms],['Slot pengawas',current.exam_slots],['Pengawas terisi',current.assigned],['Pengawas belum ditentukan',current.waiting],['Pasangan kelas dan mapel',current.subjects],['Sesi controlling',current.controlling??0]] as const):[];
  return <section className="rounded-2xl border bg-white p-4 sm:p-6 space-y-3 min-w-0">
    <header className="flex flex-wrap items-center justify-between gap-2"><h3 className="font-bold"><T>Ringkasan data ujian</T></h3><button type="button" disabled={loadedRevision!==revision||importBusy||publishBusy} onClick={()=>setRevision(v=>v+1)} className="rounded-xl border px-3 py-2 text-sm"><T>Muat Ulang Data</T></button></header>
    <p className="text-sm text-slate-600"><T>Impor jadwal dan publikasi tersedia.</T></p>
    {publishedNotice&&<p role="status" className="rounded-xl bg-emerald-50 p-3 text-sm text-emerald-800"><T>Jadwal ujian dipublikasikan.</T></p>}
    {notice&&<p role="status" className="rounded-xl bg-emerald-50 p-3 text-sm text-emerald-800"><T>Jadwal ujian tersimpan.</T></p>}
    {eventError&&<p role="alert" className="break-words text-sm text-red-800">{eventError}</p>}
    {loadedRevision!==revision&&<p role="status"><T>Memuat halaman…</T></p>}
    {ready&&!events.length&&<p className="text-sm text-slate-500"><T>Belum ada periode ujian.</T></p>}
    {ready&&events.length>0&&<><label className="block text-sm font-semibold"><T>Periode Ujian</T><select className="mt-1 w-full min-w-0 rounded-xl border border-slate-300 px-3 py-2 bg-white" value={selected} disabled={importBusy||publishBusy} onChange={e=>{setNotice(false);setPublishedNotice(false);setSummary(null);setSummaryError('');setEventId(e.target.value);}}>{events.slice(0,100).map(e=><option key={e.id} value={e.id}>{e.title} · {formatExamDate(e.date_start,language)} – {formatExamDate(e.date_end,language)} · {e.status}</option>)}</select></label>
    {events.length>100&&<p className="text-xs text-slate-500"><T>Menampilkan 100 periode terbaru.</T></p>}
    {summaryError&&<p role="alert" className="break-words text-sm text-red-800">{summaryError}</p>}
    {!current&&!summaryError&&<p role="status"><T>Memuat halaman…</T></p>}
    {current&&<><div className="grid grid-cols-2 lg:grid-cols-3 gap-2">{cards.map(([label,n])=><div key={label} className="min-w-0 rounded-xl border bg-slate-50 p-3"><p className="text-xs text-slate-600 break-words"><T>{label}</T></p><p className="text-xl font-bold tabular-nums text-slate-900">{n}</p></div>)}</div>{!current.exam_slots&&<p className="text-sm text-slate-500"><T>Belum ada penugasan ujian dalam periode ini.</T></p>}</>}
    {current&&selectedEvent&&!sameVersion&&<p role="alert" className="text-sm text-red-800"><T>Data periode berubah. Muat ulang sebelum impor.</T></p>}
    {current&&current.status==='PUBLISHED'&&<p className="text-sm text-slate-600"><T>Impor tanggal tambahan tersedia. Tanggal lain tetap utuh.</T></p>}{current&&current.status==='FINALIZED'&&<p><T>Jadwal final tidak dapat diimpor.</T></p>}
    {!editMode&&!multiMode&&current&&sameVersion&&current.status==='DRAFT'&&current.exam_slots>0&&<div className="rounded-xl border border-amber-200 bg-amber-50 p-3 space-y-2"><p className="text-sm font-bold"><T>Publikasi Jadwal Ujian</T></p><p className="text-sm"><T>Periksa izin, tugas dan ruangan sebelum publikasi. Jadwal master KBM tidak menjadi acuan selama ujian.</T></p><label className="flex items-start gap-2 text-sm"><input type="checkbox" checked={reviewed} disabled={publishBusy||importBusy} onChange={e=>setReviewed(e.target.checked)}/><T>Saya sudah memeriksa konflik lintas konteks.</T></label><button type="button" disabled={!reviewed||publishBusy||importBusy} onClick={()=>void publish()} className="rounded-xl bg-slate-900 px-4 py-2 text-white text-sm font-bold disabled:opacity-40"><T>Publikasikan Jadwal Ujian</T></button>{publishError&&<p role="alert" className="text-red-800 break-words">{publishError}</p>}</div>}
    {current&&selectedEvent&&sameVersion&&!publishBusy&&<div className="flex gap-2 flex-wrap"><button type="button" disabled={importBusy} className={`rounded-lg border px-3 py-2 ${!editMode&&!multiMode?'bg-slate-900 text-white':''}`} onClick={()=>{if((editMode||multiMode)&&window.confirm(t('Beralih mode? Pastikan perubahan sudah disimpan.'))){setEditMode(false);setMultiMode(false);}}}><T>Import Jadwal Ujian</T></button><button type="button" disabled={importBusy} className={`rounded-lg border px-3 py-2 ${editMode?'bg-slate-900 text-white':''}`} onClick={()=>{if(!editMode&&window.confirm(t('Beralih mode? Pastikan perubahan sudah disimpan.'))){setEditMode(true);setMultiMode(false);}}}><T>Edit Jadwal Ujian</T></button><button type="button" disabled={importBusy||current.status==='FINALIZED'} className={`rounded-lg border px-3 py-2 ${multiMode?'bg-slate-900 text-white':''}`} onClick={()=>{if(!multiMode&&window.confirm(t('Beralih mode? Pastikan perubahan sudah disimpan.'))){setEditMode(false);setMultiMode(true);}}}><T>Edit Jadwal Ujian (Multi)</T></button></div>}
    {multiMode&&current&&selectedEvent&&sameVersion&&!publishBusy&&<React.Fragment key={`multi:${selected}:${revision}`}><ExamMultiEditor event={selectedEvent} initialDate={multiDate} onDateChange={setMultiDate} onBusy={setImportBusy} onCancel={()=>setMultiMode(false)} onSaved={()=>{setNotice(true);setRevision(v=>v+1);}}/></React.Fragment>}
    {editMode&&current&&selectedEvent&&sameVersion&&!publishBusy&&<React.Fragment key={`editor:${selected}:${revision}`}><ExamScheduleEditor event={selectedEvent} onBusy={setImportBusy} onSaved={()=>setRevision(v=>v+1)}/></React.Fragment>}
    {!editMode&&!multiMode&&current&&selectedEvent&&sameVersion&&current.status!=='FINALIZED'&&!publishBusy&&<React.Fragment key={`${selected}:${current.updated_at}:${revision}`}><ExamMatrixImporter event={selectedEvent} summary={current} onBusy={setImportBusy} onSaved={()=>{setNotice(true);setRevision(v=>v+1);window.dispatchEvent(new Event(EXAM_CONTEXT_CHANGED));}}/></React.Fragment>}
    </>}
  </section>;
}
