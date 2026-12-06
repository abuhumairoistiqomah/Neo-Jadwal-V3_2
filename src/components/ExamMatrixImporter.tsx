import {formatExamDate} from '../domain/examDateDisplay';
import React,{useMemo,useRef,useState} from 'react';
import { T,useLanguage } from '../i18n/LanguageProvider';
import { SearchableSelect } from './ui/SearchableSelect';
import { countExamDraft,examImportTargetDates,type ExamDataSummary } from '../domain/examData';
import type { ExamEvent } from '../domain/examFoundation';
import { examMatrixFromTsv,matchingExamDates,parseExamMatrix,resolveExamMatrix,examMatrixCellIndex,correctExamMatrixCell,type ExamMatrix,type ExamImportMaster,type ExamMappings,type MappingNeed } from '../domain/examMatrixImport';
import { normalizeImportClassKey,normalizeImportKey } from '../domain/scheduleImport';
import { ExamDataRepository } from '../infrastructure/repositories/examFoundationRepository';
import { loadExamImportMaster } from '../infrastructure/repositories/examImportRepository';
const field='w-full min-w-0 rounded-xl border border-slate-300 px-3 py-2 text-sm bg-white';
const emptyMappings=():ExamMappings=>({teacher:{},class:{}});
const PAGE=40;
export function ExamMatrixImporter({event,summary,onSaved,onBusy}:{event:ExamEvent;summary:ExamDataSummary;onSaved:()=>void;onBusy:(busy:boolean)=>void}){
  const {t,language}=useLanguage();
  const repo=useMemo(()=>new ExamDataRepository(),[]);
  const [matrix,setMatrix]=useState<ExamMatrix|null>(null),[master,setMaster]=useState<ExamImportMaster|null>(null);
  const [dates,setDates]=useState<Record<string,string>>({}),[mappings,setMappings]=useState<ExamMappings>(emptyMappings);
  const [rawRows,setRawRows]=useState<unknown[][]|null>(null),[editCell,setEditCell]=useState(''),[editValue,setEditValue]=useState(''),[cellLoaded,setCellLoaded]=useState(false);
  const [paste,setPaste]=useState(''),[source,setSource]=useState(''),[error,setError]=useState('');
  const [busy,setBusy]=useState(false),[confirmed,setConfirmed]=useState(false),[page,setPage]=useState(0);
  const inFlight=useRef(false);
  const result=useMemo(()=>matrix&&master?resolveExamMatrix(matrix,event,dates,master,mappings):null,[matrix,master,event,dates,mappings]);
  const mappingRows=useMemo(()=>{const all=new Map<string,MappingNeed>();for(const kind of ['teacher','class'] as const)for(const [key,id] of Object.entries<string>(mappings[kind]))if(id)all.set(`${kind}:${key}`,{kind,token:key,candidates:[id]});for(const n of result?.needs||[]){const key=n.kind==='teacher'?normalizeImportKey(n.token):normalizeImportClassKey(n.token);all.set(`${n.kind}:${key}`,n);}return [...all.values()];},[mappings,result]);
  const errors=result?.issues.filter(x=>x.severity==='ERROR').length??0;
  const totals=result?countExamDraft(result.payload):null;
  const published=event.status==='PUBLISHED';
  const locked=event.status==='FINALIZED'||summary.status==='FINALIZED'||(published&&!summary.import_dates);
  const targetDates=result?examImportTargetDates(result.payload):[];
  const overlaps=targetDates.filter(d=>summary.import_dates?.includes(d));
  async function load(read:()=>Promise<unknown[][]>,label:string){
    if(inFlight.current||locked)return;inFlight.current=true;setBusy(true);onBusy(true);setError('');setMatrix(null);setRawRows(null);setCellLoaded(false);setEditCell('');setEditValue('');setConfirmed(false);setPage(0);setDates({});setMappings(emptyMappings());setSource('');
    try{const rows=await read();const next=parseExamMatrix(rows);const data=master||await loadExamImportMaster();setMaster(data);setRawRows(rows);setMatrix(next);setSource(label);}
    catch(e){setError(e instanceof Error?e.message:String(e));}
    finally{inFlight.current=false;setBusy(false);onBusy(false);}
  }
  async function upload(file:File){
    await load(async()=>{
      if(!/\.xlsx$/i.test(file.name)||file.size>5*1024*1024)throw new Error(t('Pilih file XLSX maksimal 5 MB.'));
      const XLSX=await import('xlsx');const workbook=XLSX.read(await file.arrayBuffer(),{type:'array',cellFormula:true,cellDates:false});
      const sheetName=workbook.SheetNames.find(n=>n.trim().toLowerCase()==='ori');
      if(!sheetName)throw new Error(t('Worksheet ori tidak ditemukan.'));
      const sheet=workbook.Sheets[sheetName];const range=XLSX.utils.decode_range(sheet['!ref']||'A1:A1');
      if(range.e.r>=3000||range.e.c>=250)throw new Error(t('Ukuran matrix melebihi batas impor.'));
      // Keep source coordinates from A1. Error cells and formulas without cache must not look empty.
      const rows=XLSX.utils.sheet_to_json<unknown[]>(sheet,{header:1,raw:true,defval:'',blankrows:true,range:{s:{r:0,c:0},e:range.e}});
      for(const key of Object.keys(sheet)){if(key.startsWith('!'))continue;const cell=sheet[key];if(cell?.t==='e'||(cell?.f&&cell.v==null)){const pos=XLSX.utils.decode_cell(key);if(pos.r<rows.length&&pos.c<250)rows[pos.r][pos.c]='#REF!';}}
      return rows;
    },file.name);
  }
  function selectCorrection(cell:string){
    const pos=examMatrixCellIndex(cell);
    if(!rawRows||!pos||pos.row>=rawRows.length||pos.column>=rawRows[pos.row].length){setError(t('Sel tidak ditemukan dalam matrix.'));return;}
    setCellLoaded(true);setEditCell(cell.trim().toUpperCase());setEditValue(String(rawRows[pos.row][pos.column]??''));setError('');setConfirmed(false);
  }
  function applyCorrection(){
    if(!rawRows||busy||!cellLoaded)return;
    if(!editValue.trim()&&!window.confirm(t('Kosongkan sel ini? Penugasan pada sel ini akan dihapus dari hasil impor.')))return;
    try{const rows=correctExamMatrixCell(rawRows,editCell,editValue);setRawRows(rows);setMatrix(parseExamMatrix(rows));setCellLoaded(false);setEditCell('');setEditValue('');setConfirmed(false);setPage(0);setError('');}
    catch(e){setError(e instanceof Error?e.message:String(e));}
  }
  async function save(){
    if(inFlight.current||locked||!result||errors||!confirmed||cellLoaded||!totals?.exam_slots)return;
    if(!window.confirm(published?`${t('Impor langsung ke jadwal publik?')} ${targetDates.map(d=>formatExamDate(d,language)).join('; ')}. ${overlaps.length?t('Tanggal yang akan ditimpa:')+' '+overlaps.map(d=>formatExamDate(d,language)).join('; '):t('Tidak ada tanggal lama yang ditimpa.')}`:t('Ganti seluruh data draft periode ini dengan hasil preview?')))return;
    inFlight.current=true;setBusy(true);onBusy(true);setError('');
    try{if(published)await repo.importPublished(event.id,summary.updated_at,result.payload,confirmed);else await repo.replaceDraft(event.id,summary.updated_at,result.payload);setMatrix(null);setRawRows(null);setEditCell('');setConfirmed(false);onSaved();}
    catch(e){setError(e instanceof Error?e.message:String(e));setConfirmed(false);}
    finally{inFlight.current=false;setBusy(false);onBusy(false);}
  }
  return <section className="rounded-2xl border bg-white p-4 sm:p-6 space-y-4 min-w-0">
    <h3 className="font-bold"><T>Upload dan preview matrix ujian</T></h3><p className="text-sm text-sky-800"><T>Gunakan template Excel biasa. Atur jam Ikhwan dan Akhwat melalui Edit Jadwal Ujian. Jam kelompok yang sudah dikonfigurasi dipertahankan saat impor ulang tanggal yang sama.</T></p><p className="text-sm text-slate-600"><T>Dua pengawas: pisahkan alias dengan koma atau titik koma; gunakan titik koma jika nama lengkap mengandung koma.</T> <code>FIQIH (RIJAL, AZZAM)</code> / <code>FIQIH (RIJAL; WAITING)</code></p>
    <p className="text-sm text-sky-800"><T>Controlling: gunakan header CONTROLLING 1 (area) dan isi nama guru, atau CONTROLLING (nama guru). Dua nama dapat dipisahkan koma atau titik koma.</T></p><p className="text-sm text-slate-600"><T>{published?'Impor jadwal publik hanya mengganti tanggal yang berisi tugas pada file. Tanggal lain tidak berubah.':'Data dibaca di browser. Simpan hanya mengganti draft terpilih; belum mempublikasikan jadwal.'}</T></p><p className="text-xs text-slate-500"><T>Rumus Excel dibaca dari nilai terakhir yang tersimpan; periksa hasil preview.</T></p>
    {locked?<p className="rounded-xl bg-amber-50 p-3 text-sm"><T>Jadwal final atau metadata impor tidak tersedia. Muat ulang data.</T></p>:<>
      <label className="block text-sm font-semibold"><T>Pilih file Excel (.xlsx)</T><input className={field} type="file" accept=".xlsx" disabled={busy} onChange={e=>{const file=e.target.files?.[0];e.target.value='';if(file)void upload(file);}}/></label>
      <details><summary className="cursor-pointer text-sm font-semibold"><T>Atau paste matrix dari Excel</T></summary><textarea className={`${field} mt-2 font-mono`} rows={5} value={paste} disabled={busy} onChange={e=>{setPaste(e.target.value);if(source==='TSV'){setMatrix(null);setRawRows(null);setEditCell('');setConfirmed(false);}}} placeholder="MONDAY\t..."/><button type="button" className="rounded-xl border px-3 py-2 text-sm font-bold" disabled={busy||!paste.trim()} onClick={()=>void load(async()=>examMatrixFromTsv(paste),'TSV')}><T>Baca matrix</T></button></details>
    </>}
    {busy&&<p role="status"><T>Memuat halaman…</T></p>}
    {error&&<p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800 break-words">{error}</p>}
    {matrix&&master&&result&&totals&&<>
      <p className="text-sm break-all"><T>Sumber</T>: {source}</p>
      <h4 className="font-bold"><T>Pemetaan hari ke tanggal</T></h4>
      {matrix.days.filter(d=>d.sessions.length).map(d=>{const choices=matchingExamDates(event,d.weekday);return <label key={d.id} className="grid grid-cols-1 sm:grid-cols-2 gap-1 items-center text-sm"><span>{d.label} · {d.id}</span><select className={field} disabled={busy} value={dates[d.id]||(choices.length===1?choices[0]:'')} onChange={e=>{setDates(old=>({...old,[d.id]:e.target.value}));setConfirmed(false);setPage(0);}}><option value=""><T>Pilih tanggal</T></option>{choices.map(x=><option key={x} value={x}>{formatExamDate(x,language)}</option>)}</select></label>;})}
      {mappingRows.length>0&&<>
        <h4 className="font-bold"><T>Pemetaan master data</T></h4>
        <p className="text-xs text-slate-600"><T>Pilih identitas yang benar. Pemetaan ini hanya berlaku pada impor sekarang.</T></p>
        {mappingRows.map(n=>{
          const key=n.kind==='teacher'?normalizeImportKey(n.token):normalizeImportClassKey(n.token);
          const options=n.kind==='teacher'
            ?master.teachers.filter(x=>x.is_active).map(x=>({value:x.id,label:x.full_name}))
            :master.classes.filter(x=>x.is_active).map(x=>({value:x.id,label:`${x.display_name} (${x.code})`}));
          options.sort((a,b)=>Number(n.candidates.includes(b.value))-Number(n.candidates.includes(a.value))||a.label.localeCompare(b.label));
          const selected=mappings[n.kind][key]||'';
          const updateMapping=(id:string)=>{
            setMappings(old=>({...old,[n.kind]:{...old[n.kind],[key]:id}}));
            setConfirmed(false);setPage(0);
          };
          return <div key={`${n.kind}:${key}`} className="grid grid-cols-1 sm:grid-cols-2 gap-1 items-center text-sm min-w-0">
            <span className="break-words">{n.kind==='teacher'?t('Pengawas'):t('Kelas')}: {n.token}</span>
            <div className="flex items-center gap-2 min-w-0">
              <SearchableSelect className="flex-1" disabled={busy} value={selected} onChange={updateMapping} options={options} placeholder={n.kind==='teacher'?t('Cari Nama Guru... (Autocomplete)'):t('Cari kelas...')}/>
              {selected&&<button type="button" className="shrink-0 rounded-lg border border-slate-300 px-2 py-2 text-xs disabled:opacity-40" disabled={busy} onClick={()=>updateMapping('')}><T>Reset</T></button>}
            </div>
          </div>;
        })}
      </>}
      {Object.values(mappings.teacher).some(Boolean)||Object.values(mappings.class).some(Boolean)?<button className="rounded-lg border px-3 py-2 text-sm" disabled={busy} onClick={()=>{setMappings(emptyMappings());setConfirmed(false);setPage(0);}}><T>Reset pemetaan</T></button>:null}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">{([['Slot pengawas',totals.exam_slots],['Pengawas terisi',totals.assigned],['Pengawas belum ditentukan',totals.waiting],['Sesi controlling',result.payload.controlling?.length??0],['Blocking error',errors]] as const).map(([label,n])=><div key={label} className="rounded-xl border bg-slate-50 p-3 min-w-0"><p className="text-xs break-words"><T>{label}</T></p><p className="text-xl font-bold">{n}</p></div>)}</div>
      {result.issues.length>0&&<div className="rounded-xl border p-3 space-y-3">
        <p className="text-sm font-bold"><T>Validasi impor</T>: {errors} <T>Blocking error</T> · {result.issues.length-errors} <T>Peringatan</T></p>
        {errors>0&&<p className="text-sm text-red-800"><T>Perbaiki error atau pemetaan sebelum mencentang persetujuan. Peringatan saja tidak memblokir impor.</T></p>}
        <div className="max-h-72 overflow-auto space-y-2" tabIndex={0}>{result.issues.map((x,i)=><div key={i} className="flex flex-wrap items-center gap-2"><p className={`flex-1 min-w-0 text-sm break-words ${x.severity==='ERROR'?'text-red-800':'text-amber-800'}`}>{x.severity} · {x.cell}: {x.message}</p>{examMatrixCellIndex(x.cell)&&<button type="button" disabled={busy} className="rounded-lg border px-2 py-1 text-xs shrink-0" onClick={()=>selectCorrection(x.cell)}><T>Koreksi sel</T></button>}</div>)}</div>
      </div>}
      {rawRows&&<div className="rounded-xl border border-sky-200 bg-sky-50 p-3 space-y-2">
        <h4 className="font-bold text-sm"><T>Koreksi sel matrix</T></h4><p className="text-xs text-slate-600"><T>Perbaikan hanya berlaku pada impor ini. File Excel asli tidak berubah.</T></p>
        <div className="flex flex-wrap gap-2 items-center"><input className="w-28 rounded-lg border bg-white px-2 py-2 text-sm" aria-label={t('Alamat sel')} placeholder="AD22" value={editCell} disabled={busy} onChange={e=>{setCellLoaded(false);setEditCell(e.target.value.toUpperCase());setEditValue('');setConfirmed(false);}}/><button type="button" className="rounded-lg border bg-white px-3 py-2 text-sm" disabled={busy||!editCell} onClick={()=>selectCorrection(editCell)}><T>Baca sel</T></button></div>
        {editCell&&cellLoaded&&<><textarea className={field} rows={3} value={editValue} disabled={busy} aria-label={t('Isi sel')} onChange={e=>{setEditValue(e.target.value);setConfirmed(false);}}/><button type="button" className="rounded-lg bg-slate-900 text-white px-3 py-2 text-sm" disabled={busy||!cellLoaded||!examMatrixCellIndex(editCell)} onClick={applyCorrection}><T>Terapkan koreksi dan validasi ulang</T></button><button type="button" className="rounded-lg border bg-white px-3 py-2 text-sm ml-2" disabled={busy} onClick={()=>{setCellLoaded(false);setEditCell('');setEditValue('');}}><T>Batal</T></button></>}
      </div>}
      <h4 className="font-bold"><T>Preview jadwal ujian</T></h4>
      <div className="overflow-x-auto rounded-xl border" tabIndex={0}><table className="w-full text-sm min-w-[680px]"><thead className="bg-slate-100"><tr>{['Sumber','Tanggal','Sesi','Ruang','Pengawas','Kelas dan mapel'].map(x=><th key={x} className="p-2 text-left"><T>{x}</T></th>)}</tr></thead><tbody>{result.preview.slice(page*PAGE,(page+1)*PAGE).map(x=><tr key={`${x.cell}:${x.date}`} className="border-t align-top"><td className="p-2" title={x.raw}>{x.cell}</td><td className="p-2 whitespace-nowrap">{formatExamDate(x.date,language)}</td><td className="p-2">{x.session}</td><td className="p-2">{x.room}</td><td className="p-2 break-words">{x.teacher}</td><td className="p-2 break-words">{x.dutyKind==='CONTROLLING'?<span className="text-sky-700 font-semibold">CONTROLLING</span>:x.participants.join('; ')}</td></tr>)}</tbody></table></div>
      <div className="flex flex-wrap items-center gap-2 text-sm"><button className="rounded-lg border px-3 py-2" disabled={page===0} onClick={()=>setPage(p=>p-1)} aria-label={t('Sebelumnya')}>‹</button><span>{result.preview.length?`${page*PAGE+1}–${Math.min((page+1)*PAGE,result.preview.length)} / ${result.preview.length}`:'0'}</span><button className="rounded-lg border px-3 py-2" disabled={(page+1)*PAGE>=result.preview.length} onClick={()=>setPage(p=>p+1)} aria-label={t('Berikutnya')}>›</button></div>
      {published?<div className="rounded-xl bg-amber-50 p-3 text-sm break-words space-y-1"><p><T>Tanggal impor:</T> {targetDates.map(d=>formatExamDate(d,language)).join('; ')}</p><p className="font-bold"><T>{overlaps.length?'Tanggal yang akan ditimpa:':'Tidak ada tanggal lama yang ditimpa.'}</T> {overlaps.map(d=>formatExamDate(d,language)).join('; ')}</p><p><T>Seluruh ruang pada tanggal impor diganti. Sesi dengan izin aktif dan penugasan dengan histori Badal harus tetap sesuai. Periksa juga controlling.</T></p></div>:<p className="rounded-xl bg-amber-50 p-3 text-sm break-words"><T>Seluruh data draft lama pada periode ini akan diganti, bukan ditambahkan. Periksa semua tanggal dan pengawas.</T> ({summary.exam_slots} → {totals.exam_slots}) · <T>Sesi controlling</T>: {summary.controlling??0} → {result.payload.controlling?.length??0}</p>}
      <label className="flex items-start gap-2 text-sm"><input type="checkbox" className="mt-1" checked={confirmed} disabled={busy||errors>0||locked||cellLoaded||!totals.exam_slots} onChange={e=>setConfirmed(e.target.checked)}/><T>{published?'Saya sudah memeriksa preview, konflik lintas konteks dan menyetujui penimpaan tanggal.':'Saya sudah memeriksa preview dan menyetujui penggantian draft.'}</T></label>
      <button type="button" disabled={busy||locked||errors>0||!confirmed||cellLoaded||!totals.exam_slots} onClick={()=>void save()} className="rounded-xl bg-slate-900 text-white px-4 py-3 font-bold text-sm disabled:opacity-40"><T>{published?'Simpan ke jadwal publik':'Simpan hasil impor sebagai draft'}</T></button>
    </>}
  </section>;
}
