import {EXAM_CONTEXT_CHANGED} from '../domain/examSchedule';
import {formatExamDate} from '../domain/examDateDisplay';
import { maintainExam } from '../infrastructure/repositories/examMaintenanceRepository';
import { ExamDataReadiness } from './ExamDataReadiness';
import React, { useEffect, useMemo, useState } from 'react';
import { CalendarRange, FileDown, RefreshCw } from 'lucide-react';
import { T, useLanguage } from '../i18n/LanguageProvider';
import { getCurrentUserContext } from '../infrastructure/auth/supabaseAuthRepository';
import { ExamFoundationRepository } from '../infrastructure/repositories/examFoundationRepository';
import { examDraftValid, type ExamEvent, type ExamEventDraft } from '../domain/examFoundation';
import { getSchoolTodayISO } from '../domain/date';
const emptyDraft = (): ExamEventDraft => ({ title:'', date_start:getSchoolTodayISO(), date_end:getSchoolTodayISO() });
const field = 'w-full min-w-0 rounded-xl border border-slate-300 px-3 py-2 text-sm bg-white';
const isStaff = async () => Boolean((await getCurrentUserContext())?.roles.some(r=>r==='ADMIN'||r==='WAKASEK'));
export function ExamPeriodAdmin() {
  const {t,language}=useLanguage();
  const repo=useMemo(()=>new ExamFoundationRepository(),[]);
  const [events,setEvents]=useState<ExamEvent[]>([]);
  const [draft,setDraft]=useState<ExamEventDraft>(emptyDraft);
  const editingPublished=events.find(e=>e.id===draft.id&&e.status==='PUBLISHED');
  const [loading,setLoading]=useState(true);
  const [busy,setBusy]=useState(false);
  const [authorized,setAuthorized]=useState(false);
  const [error,setError]=useState('');
  const [message,setMessage]=useState('');
  const [revision,setRevision]=useState(0);
  useEffect(()=>{
    let live=true;
    setLoading(true);setError('');setAuthorized(false);setEvents([]);
    void (async()=>{
      try {
        if(!await isStaff()) throw new Error(t('Login WAKASEK/ADMIN diperlukan.'));
        const rows=await repo.listEvents();
        if(live){setEvents(rows);setAuthorized(true);}
      } catch(e){if(live)setError(e instanceof Error?e.message:String(e));}
      finally{if(live)setLoading(false);}
    })();
    return ()=>{live=false;};
  },[repo,revision]);
  async function save(e:React.FormEvent){
    e.preventDefault();if(!authorized||busy||loading||!examDraftValid(draft))return;
    setBusy(true);setError('');setMessage('');
    try{if(editingPublished){
      const shrinks=draft.date_start>editingPublished.date_start||draft.date_end<editingPublished.date_end;
      const warning=shrinks?'\nJadwal, Homeroom, Controlling, Badal, dan izin ujian di luar rentang baru akan diarsipkan (histori tetap tersimpan). Izin reguler tidak berubah.':'\nTanggal tambahan belum memiliki jadwal sampai diimpor.';
      if(!window.confirm(`${editingPublished.title}\n${editingPublished.date_start} – ${editingPublished.date_end} → ${draft.date_start} – ${draft.date_end}${warning}\nSimpan perubahan periode terpublikasi?`))return;
      await repo.updatePublished(draft);setMessage(t('Periode ujian terpublikasi diperbarui.'));window.dispatchEvent(new Event(EXAM_CONTEXT_CHANGED));
    }else{await repo.saveDraft(draft);setMessage(t('Draft periode ujian tersimpan.'));}setDraft(emptyDraft());setRevision(v=>v+1);}
    catch(e){setError(e instanceof Error?e.message:String(e));}
    finally{setBusy(false);}
  }
  async function archive(event:ExamEvent){if(!authorized||busy||!window.confirm(t('Arsipkan periode draft ini?')))return;setBusy(true);setError('');setMessage('');try{await maintainExam(event.id,event.updated_at,'EVENT_DELETE',{});setDraft(emptyDraft());setRevision(v=>v+1);}catch(e){setError(e instanceof Error?e.message:String(e));}finally{setBusy(false);}}
  return <section className="space-y-4 rounded-2xl border border-slate-200 bg-white p-4 sm:p-6 min-w-0">
    <header className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-lg font-black text-slate-900 flex items-center gap-2"><CalendarRange size={20}/><T>Periode Ujian</T></h2><button type="button" disabled={loading||busy} onClick={()=>setRevision(v=>v+1)} className="rounded-xl border px-3 py-2 flex items-center gap-2 text-sm"><RefreshCw size={16}/><T>Muat Ulang Data</T></button></header>
    <p className="rounded-xl bg-amber-50 border border-amber-200 p-3 text-sm text-amber-900"><T>Periode draft dapat dipublikasikan setelah jadwal diimpor.</T></p>
    {error&&<p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800 break-words">{error}</p>}
    {message&&<p role="status" className="rounded-xl bg-emerald-50 p-3 text-sm text-emerald-800">{message}</p>}
    {loading&&<p role="status"><T>Memuat halaman…</T></p>}
    {authorized&&!loading&&<>
      <form onSubmit={save} className="space-y-3">
        <h3 className="font-bold"><T>{editingPublished?'Edit periode ujian terpublikasi':draft.id?'Edit draft ujian':'Buat draft ujian'}</T></h3>
        <label className="block text-sm font-semibold"><T>Nama periode ujian</T><input className={field} required maxLength={160} value={draft.title} onChange={e=>setDraft(v=>({...v,title:e.target.value}))}/></label>
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3"><label className="text-sm font-semibold"><T>Tanggal mulai</T><input className={field} type="date" required value={draft.date_start} onChange={e=>setDraft(v=>({...v,date_start:e.target.value}))}/>{draft.date_start&&<span className="block mt-1 text-xs font-normal text-slate-600 break-words">{formatExamDate(draft.date_start,language)}</span>}</label><label className="text-sm font-semibold"><T>Tanggal selesai</T><input className={field} type="date" required min={draft.date_start} value={draft.date_end} onChange={e=>setDraft(v=>({...v,date_end:e.target.value}))}/>{draft.date_end&&<span className="block mt-1 text-xs font-normal text-slate-600 break-words">{formatExamDate(draft.date_end,language)}</span>}</label></div>
        <div className="flex flex-wrap gap-2"><button type="submit" disabled={busy||!examDraftValid(draft)} className="rounded-xl bg-slate-900 text-white px-4 py-2 text-sm font-bold disabled:opacity-40"><T>{editingPublished?'Simpan perubahan':'Simpan draft'}</T></button><button type="button" disabled={busy} onClick={()=>setDraft(emptyDraft())} className="rounded-xl border px-4 py-2 text-sm"><T>Batal</T></button></div>
      </form>
      <h3 className="font-bold"><T>Daftar periode ujian</T></h3>
      {!events.length&&<p className="text-sm text-slate-500"><T>Belum ada periode ujian.</T></p>}
      {events.slice(0,100).map(event=><div key={event.id} className="rounded-xl border p-3 flex flex-wrap items-center justify-between gap-2"><div className="min-w-0"><p className="font-semibold break-words">{event.title}</p><p className="text-xs text-slate-500">{formatExamDate(event.date_start,language)} – {formatExamDate(event.date_end,language)} · {event.status}</p></div>{event.status!=='FINALIZED'&&<div className="flex gap-2"><button type="button" disabled={busy} onClick={()=>{setDraft(event);setMessage('');}} className="rounded-lg border px-3 py-2 text-sm"><T>Edit</T></button>{event.status==='DRAFT'&&<button type="button" disabled={busy} onClick={()=>void archive(event)} className="rounded-lg border text-red-800 px-3 py-2 text-sm"><T>Arsipkan</T></button>}</div>}</div>)}
      {events.length>100&&<p className="text-xs text-slate-500"><T>Menampilkan 100 periode terbaru.</T></p>}
    </>}
  </section>;
}
export function ExamFoundationAdmin({page,onNavigate}:{page:'exam-periods'|'exam-import';onNavigate:(page:'exam-periods'|'exam-import')=>void}) {
  return <div className="space-y-4 min-w-0">
    <header className="neo-hero"><div className="neo-hero-copy min-w-0"><p className="neo-eyebrow">EX06 · EXAM ADMINISTRATION</p><h2><T>Ujian</T></h2><p className="neo-hero-description"><T>Persiapan ujian tanpa mengubah jadwal reguler.</T></p></div></header>
    <div className="flex flex-wrap gap-2">{(['exam-periods','exam-import'] as const).map((id)=><button key={id} type="button" aria-current={page===id?'page':undefined} onClick={()=>onNavigate(id)} className={`rounded-xl border px-3 py-2 text-sm font-semibold ${page===id?'bg-slate-900 text-white':'bg-white'}`}><T>{id==='exam-periods'?'Periode Ujian':'Import Jadwal Ujian'}</T></button>)}</div>
    {page==='exam-periods'?<ExamPeriodAdmin/>:<section className="rounded-2xl border bg-white p-4 sm:p-6 space-y-3"><h2 className="text-lg font-black"><T>Import Jadwal Ujian</T></h2><p className="text-sm text-slate-600"><T>Unduh template matrix, isi jadwal, lalu impor ke periode terpilih.</T></p><a className="inline-flex items-center gap-2 rounded-xl bg-slate-900 text-white px-4 py-3 text-sm font-bold" href={`${(import.meta as ImportMeta & {env?: {BASE_URL?: string}}).env?.BASE_URL || "/"}templates/exam-import-v0.1.xlsx`} download="NEO-JADWAL-Template-Ujian-v0.3-Controlling.xlsx"><FileDown size={18}/><T>Unduh Template Excel</T></a></section>}
    {page==='exam-import'&&<ExamDataReadiness/>}

  </div>;
}
