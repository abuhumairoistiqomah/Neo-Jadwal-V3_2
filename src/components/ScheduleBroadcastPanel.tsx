import React,{useEffect,useState,useMemo,useRef} from 'react';
import {activeBroadcasts,broadcastClassGroup,broadcastLabel,renderBroadcast,type BroadcastClass,type BroadcastDraft,type ScheduleBroadcast} from '../domain/schedule/scheduleBroadcast';
import {getSchoolTodayISO} from '../domain/date';
import type {ParentSchedule} from '../domain/schedule/parentScheduleExport';
import {readClassBroadcasts,readBroadcastManagement,saveBroadcast} from '../infrastructure/broadcast/scheduleBroadcastRepository';
import {createParentBroadcastFile,downloadParentFile} from '../infrastructure/browser/parentScheduleExport';
import {getErrorMessage} from '../domain/errorMessage';
import {beginBroadcastCopy,legacyBroadcastCopy} from '../infrastructure/browser/broadcastClipboard';
const btn='rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm font-semibold text-slate-800 disabled:opacity-50';
const primary='rounded-lg bg-blue-700 px-3 py-2 text-sm font-semibold text-white disabled:opacity-50';
const field='w-full rounded-lg border border-slate-300 bg-white p-2 text-sm text-slate-800';
const errorText=(e:unknown)=>getErrorMessage(e,'Gagal memproses BC. Silakan coba lagi.');
const emptyDraft=():BroadcastDraft=>({body:'',expires_on:getSchoolTodayISO(),enabled:true,class_ids:[]});

/** Public reader. Never uses admin list; fail closed if lookup fails. */
export function ScheduleBroadcastShare({schedule,filename,revision,simple=false}:{
 schedule:ParentSchedule;filename:string;revision:number;simple?:boolean;
 // Compatibility with projects lacking React JSX IntrinsicAttributes. React consumes key; do not read or forward it.
 key?: string | number;
}){
 const [rows,setRows]=useState<ScheduleBroadcast[]>([]);
 const [ready,setReady]=useState(false),[lookupError,setLookupError]=useState('');
 const [selected,setSelected]=useState(''),[reload,setReload]=useState(0);
 const [prepared,setPrepared]=useState<{key:string;file:File}|null>(null),[imageError,setImageError]=useState('');
 const [retryImage,setRetryImage]=useState(0),[notice,setNotice]=useState(''),[sharing,setSharing]=useState(false);
 const [failedNativeKey,setFailedNativeKey]=useState('');
 const [clipboardResult,setClipboardResult]=useState<{scope:string;phase:'pending'|'copied'|'failed'}|null>(null);
 const copyAttempt=useRef(0);
 useEffect(()=>{
  let cancelled=false,request=0;
  const load=async()=>{const n=++request;try{const result=await readClassBroadcasts(schedule.className);if(!cancelled&&n===request){setRows(result);setLookupError('');setReady(true);}}
   catch(e){if(!cancelled&&n===request){setRows([]);setLookupError(errorText(e));setReady(true);}}};
  setReady(false);setRows([]);setNotice('');void load();
  const timer=window.setInterval(()=>void load(),30000);
  const focus=()=>{if(document.visibilityState==='visible')void load();};
  window.addEventListener('focus',focus);document.addEventListener('visibilitychange',focus);
  return()=>{cancelled=true;window.clearInterval(timer);window.removeEventListener('focus',focus);document.removeEventListener('visibilitychange',focus);};
 },[schedule.className,revision,reload]);
 const active=activeBroadcasts(rows);
 const chosen=simple?active[0]:(active.find(b=>b.id===selected)??active[0]);
 const caption=chosen?renderBroadcast(chosen.body,schedule):'';
 // Stable key means unrelated re-renders do not restart file preparation. Any schedule edit invalidates the old file.
 const key=JSON.stringify({schedule,filename});
 const shouldPrepare=Boolean(chosen&&schedule.days.length);
 useEffect(()=>{
  let cancelled=false;setImageError('');
  if(!shouldPrepare){setPrepared(null);return;}
  const timer=window.setTimeout(()=>{
   const args=JSON.parse(key) as {schedule:ParentSchedule;filename:string};
   void createParentBroadcastFile(args.schedule,args.filename).then(file=>{if(!cancelled)setPrepared({key,file});}).catch(e=>{if(!cancelled){setPrepared(null);setImageError(errorText(e));}});
  },250);
  return()=>{cancelled=true;window.clearTimeout(timer);};
 },[key,shouldPrepare,retryImage]);
 const file=prepared?.key===key?prepared.file:null;
 const shareData=file?{files:[file],text:caption}:null;
 let supported=false;
 try{supported=Boolean(shareData&&typeof navigator.share==='function'&&typeof navigator.canShare==='function'&&navigator.canShare(shareData));}catch{/* fallback */}
 const validNow=()=>Boolean(chosen&&activeBroadcasts([chosen]).length);
 const copyScope=JSON.stringify([key,chosen?.id,caption,revision]);
 const copyPhase=chosen&&clipboardResult?.scope===copyScope?clipboardResult.phase:null;
 const copyBackup=(manual=false)=>{
  if(!validNow()||!caption)return;
  const attempt=++copyAttempt.current;
  setClipboardResult({scope:copyScope,phase:'pending'});
  // Manual retry can use the legacy copy path while the user gesture is fresh.
  const result=manual&&copyPhase==='failed'&&legacyBroadcastCopy(caption)
   ?Promise.resolve(true)
   :beginBroadcastCopy(()=>navigator.clipboard.writeText(caption),()=>legacyBroadcastCopy(caption));
  void result.then(ok=>{if(attempt===copyAttempt.current)setClipboardResult({scope:copyScope,phase:ok?'copied':'failed'});});
 };
 const clipboardFeedback=chosen&&copyPhase?<div className="space-y-1 text-xs text-slate-600" aria-live="polite">
  {copyPhase==='pending'?<p>Menyiapkan cadangan BC…</p>:copyPhase==='copied'?<p className="text-emerald-700">BC disalin. Jika caption WhatsApp kosong, tekan Tempel / Paste sebelum mengirim.</p>:<>
   <p>BC belum berhasil disalin. Salin ulang atau pilih teks berikut secara manual.</p>
   <button type="button" className={btn} onClick={()=>copyBackup(true)}>Salin ulang BC</button>
   <textarea aria-label="Teks BC untuk disalin manual" className={field} rows={4} readOnly value={caption} onFocus={e=>e.currentTarget.select()}/>
  </>}
 </div>:null;
 const share=()=>{
  if(!validNow()||!shareData||!supported||sharing){setNotice('BC atau dokumen belum tersedia. Muat ulang BC jika diperlukan.');return;}
  // Call synchronously from the click. Never await PDF generation or network before navigator.share.
  setSharing(true);setNotice('');
  copyBackup(); // Start clipboard and native share in the same click; do not await either first.
  try{void navigator.share(shareData).then(()=>setNotice(simple?'Periksa lampiran dan BC di WhatsApp sebelum mengirim.':'Menu berbagi selesai. Pastikan lampiran dan BC tampil di WhatsApp sebelum menekan Kirim.')).catch(e=>{if(e?.name!=='AbortError'){setFailedNativeKey(key);setNotice(simple?'Berbagi langsung gagal. Tekan tombol sekali lagi untuk membuka WhatsApp dan mengunduh jadwal.':'Perangkat gagal berbagi dokumen + BC. Gunakan Unduh jadwal dan Salin BC di bawah.');}}).finally(()=>setSharing(false));}
  catch{setSharing(false);setFailedNativeKey(key);setNotice(simple?'Tekan tombol sekali lagi untuk membuka WhatsApp dan mengunduh jadwal.':'Menu berbagi tidak tersedia. Gunakan cara manual.');}
 };
 const copy=()=>copyBackup(true);
 // One teacher-facing action. A native share target cannot be preselected by a website.
 // If files cannot be shared, open WhatsApp with the text and download the same prepared file.
 const shareSimple=()=>{
  if(sharing)return;
  if(!validNow()){setRows(old=>activeBroadcasts(old));setNotice('BC tidak tersedia.');return;}
  if(!file){if(imageError){setRetryImage(v=>v+1);setNotice('');}return;}
  if(supported&&failedNativeKey!==key){share();return;}
  copyBackup();
  try{
   downloadParentFile(file);
   const link=document.createElement('a');link.href=`https://wa.me/?text=${encodeURIComponent(caption)}`;
   link.target='_blank';link.rel='noopener noreferrer';document.body.appendChild(link);link.click();link.remove();
   setNotice('Unduhan jadwal dimulai. Pilih grup WhatsApp lalu lampirkan file yang diunduh.');
  }catch(e){setNotice(errorText(e));}
 };
 if(simple){
  const label=!ready?'Memeriksa BC…':!chosen?'BC tidak tersedia':sharing?'Membuka menu berbagi…':!file?(imageError?'Coba lagi — Share BC':'Menyiapkan PDF…'):'Share BC ke Orang Tua';
  // The minimum height keeps room for the WhatsApp hint, so the schedule below does not move when it appears.
  return <section className="space-y-1 min-h-[76px] md:min-h-[60px]" data-export-ignore="true">
   <button type="button" className="rounded-lg bg-emerald-700 px-4 py-2.5 text-sm font-bold text-white disabled:bg-slate-200 disabled:text-slate-500" disabled={!ready||!chosen||sharing||(!file&&!imageError)} onClick={shareSimple}>{label}</button>
   {lookupError&&<p className="text-xs text-slate-600" role="status">BC belum dapat diperiksa. Sistem mencoba lagi otomatis.</p>}
   {imageError&&<p className="text-xs text-red-700" role="alert">{imageError}</p>}
   {file?.name.endsWith('_raster.pdf')&&<p className="text-xs text-slate-600">PDF menggunakan gambar berkualitas tinggi karena ada karakter khusus.</p>}
   {chosen&&file&&!copyPhase&&<p className="text-xs text-slate-600">Jika caption WhatsApp kosong, coba Tempel / Paste BC sebelum mengirim.</p>}
   {clipboardFeedback}
   {notice&&<p className="text-xs text-slate-600" role="status">{notice}</p>}
  </section>;
 }
 return <section className="mt-3 space-y-2 border-t border-blue-100 pt-3" data-export-ignore="true">
  <div className="flex flex-wrap items-center justify-between gap-2"><strong className="text-sm">Share PDF + BC <span className="font-normal text-xs text-slate-500">(Eksperimental)</span></strong><button type="button" className={btn} onClick={()=>setReload(x=>x+1)}>Muat ulang BC</button></div>
  {!ready?<p className="text-xs" role="status">Memeriksa BC aktif…</p>:!chosen?<p className="text-sm text-slate-600" role="status">{lookupError?'BC tidak dapat diperiksa. '+lookupError:'BC tidak tersedia untuk kelas ini (belum dibuat, nonaktif, atau kedaluwarsa).'}</p>:<>
   <p className="text-xs font-semibold text-emerald-700">BC tersedia · hingga {chosen.expires_on} (WIB)</p>
   {active.length>1&&<label className="block text-xs font-semibold">Pilih BC<select className={field} value={chosen.id} onChange={e=>{setSelected(e.target.value);setNotice('');}}>{active.map(b=><option key={b.id} value={b.id}>{broadcastLabel(b)} · {b.expires_on}</option>)}</select></label>}
   {file?.name.endsWith('_raster.pdf')&&<p className="text-xs text-slate-600">Karakter khusus: PDF raster digunakan agar tulisan tetap utuh. Untuk teks yang dapat diseleksi, gunakan Cetak HTML.</p>}
   <label className="block text-xs font-semibold">Preview BC<textarea className={field} rows={6} readOnly value={caption}/></label>
   <button type="button" disabled={!file||!supported||sharing} className="rounded-lg bg-emerald-700 px-4 py-2 text-sm font-bold text-white disabled:opacity-50" onClick={share}>{sharing?'Membuka menu berbagi…':'Share PDF + BC'}</button>
   {!file&&!imageError&&<p className="text-xs" role="status">Menyiapkan PDF jadwal…</p>}
   {imageError&&<p className="text-xs text-red-700" role="alert">{imageError} <button type="button" className="underline" onClick={()=>setRetryImage(x=>x+1)}>Coba lagi</button></p>}
   {file&&!supported&&<p className="text-xs text-slate-600">Perangkat ini tidak mendukung berbagi dokumen + teks langsung. Gunakan fallback.</p>}
   <div className="flex flex-wrap gap-2"><button type="button" disabled={!file} className={btn} onClick={()=>{if(file&&validNow())downloadParentFile(file);}}>Unduh jadwal</button><button type="button" className={btn} onClick={()=>void copy()}>Salin BC</button></div>
   {clipboardFeedback}
   <p className="text-xs text-slate-500">Pilih WhatsApp dan grup tujuan di menu berbagi. Jika caption kosong, tempel BC yang disalin atau gunakan Salin BC. Pengiriman tetap dikonfirmasi oleh guru.</p>
  </>}
  {notice&&<p className="text-xs" role="status">{notice}</p>}
 </section>;
}

/** Staff-only panel, kept at the bottom and collapsed by default. Server checks all mutations. */
export function ScheduleBroadcastGenerator({onChanged}:{onChanged:()=>void}){
 const [open,setOpen]=useState(false),[classes,setClasses]=useState<BroadcastClass[]>([]),[rows,setRows]=useState<ScheduleBroadcast[]>([]);
 const [draft,setDraft]=useState<BroadcastDraft>(emptyDraft),[original,setOriginal]=useState<ScheduleBroadcast|undefined>();
 const [query,setQuery]=useState(''),[group,setGroup]=useState('Semua');
 const [busy,setBusy]=useState(false),[loaded,setLoaded]=useState(false),[message,setMessage]=useState(''),[error,setError]=useState('');
 const load=async()=>{setBusy(true);setError('');setLoaded(false);try{const result=await readBroadcastManagement();setClasses(result.classes);setRows(result.broadcasts);setLoaded(true);}catch(e){setError(errorText(e));}finally{setBusy(false);}};
 const toggle=()=>{setOpen(!open);if(!open&&!loaded&&!busy)void load();};
 const visible=useMemo(()=>classes.filter(c=>(c.available||draft.class_ids.includes(c.id))&&(group==='Semua'||broadcastClassGroup(c)===group)&&c.name.toLowerCase().includes(query.trim().toLowerCase())),[classes,draft.class_ids,group,query]);
 const change=(patch:Partial<BroadcastDraft>)=>setDraft(d=>({...d,...patch}));
 const reset=()=>{setOriginal(undefined);setDraft(emptyDraft());};
 const edit=(b:ScheduleBroadcast,duplicate=false)=>{setOriginal(duplicate?undefined:b);setDraft({body:b.body,expires_on:duplicate&&b.expires_on<getSchoolTodayISO()?getSchoolTodayISO():b.expires_on,enabled:duplicate?true:b.enabled,class_ids:[...(b.class_ids??[])]});setMessage('');setError('');};
 const persist=async(value:BroadcastDraft,record?:ScheduleBroadcast,clear=true)=>{setBusy(true);setError('');setMessage('');try{await saveBroadcast(value,record);setMessage('BC berhasil disimpan.');if(clear)reset();onChanged();await load();}catch(e){setError(errorText(e));}finally{setBusy(false);}};
 const previewClass=classes.find(c=>draft.class_ids.includes(c.id));
 const preview=renderBroadcast(draft.body,{className:previewClass?.name??'Nama kelas',temporary:false,days:[{name:'Contoh hari',date:getSchoolTodayISO(),rows:[]}]});
 return <section className="rounded-xl border border-blue-200 bg-white p-4 space-y-3" data-export-ignore="true">
  <button type="button" className="flex w-full justify-between items-center text-left font-bold" onClick={toggle} aria-expanded={open}>BC Generator <span className="text-xs font-normal">{open?'Sembunyikan ▲':'Tampilkan ▼'}</span></button>
  {open&&<><div className="flex flex-wrap items-center justify-between gap-2"><p className="text-xs text-slate-600">Buat BC satu kali untuk beberapa kelas. Isi hanya informasi yang boleh dibagikan kepada orang tua (dapat dibaca Guest).</p><button type="button" disabled={busy} className={btn} onClick={()=>void load()}>Muat ulang daftar</button></div>
   {error&&<p className="text-sm text-red-700" role="alert">{error}</p>}{message&&<p className="text-sm text-emerald-700" role="status">{message}</p>}
   <fieldset disabled={busy||!loaded} className="space-y-3 disabled:opacity-60">
    <legend className="text-sm font-bold">{original?'Edit BC':'Buat BC baru'}</legend>
    <label className="block text-sm font-semibold">1. Format Broadcast (BC)<textarea className={field} rows={8} value={draft.body} onChange={e=>change({body:e.target.value})}/></label>
    <div className="flex flex-wrap gap-1">{['{kelas}','{periode}','{hari}','{tanggal}'].map(v=><button type="button" key={v} className={btn} onClick={()=>setDraft(d=>({...d,body:d.body+' '+v}))}>{v}</button>)}</div>
    <label className="block text-sm font-semibold">2. Tanggal terakhir BC berlaku<input type="date" className={field} value={draft.expires_on} onChange={e=>change({expires_on:e.target.value})}/></label><p className="text-xs text-slate-600">Berlaku sampai akhir tanggal tersebut (WIB), tidak bergantung pada minggu jadwal yang dibuka.</p>
    <div className="text-sm font-semibold">3. Kelas yang menerima BC · {draft.class_ids.length} dipilih</div>
    <input className={field} placeholder="Cari kelas…" value={query} onChange={e=>setQuery(e.target.value)}/><select className={field} value={group} onChange={e=>setGroup(e.target.value)}>{['Semua','SD','SMP','SMA','Sementara','Lainnya'].map(g=><option key={g}>{g}</option>)}</select>
    <div className="flex flex-wrap gap-2"><button type="button" className={btn} onClick={()=>setDraft(d=>({...d,class_ids:[...new Set([...d.class_ids,...visible.filter(c=>c.available).map(c=>c.id)])]}))}>Pilih semua hasil filter</button><button type="button" className={btn} onClick={()=>setDraft(d=>({...d,class_ids:d.class_ids.filter(id=>!visible.some(c=>c.id===id))}))}>Hapus pilihan hasil filter</button></div>
    <div className="max-h-64 overflow-auto rounded-lg border p-3 space-y-2">{visible.map(c=><label key={c.id} className="flex items-center gap-2 text-sm"><input type="checkbox" checked={draft.class_ids.includes(c.id)} disabled={!c.available&&!draft.class_ids.includes(c.id)} onChange={e=>setDraft(d=>({...d,class_ids:e.target.checked?[...new Set([...d.class_ids,c.id])]:d.class_ids.filter(id=>id!==c.id)}))}/>{c.name}{!c.available?' (arsip/nonaktif)':''}</label>)}{!visible.length&&<p className="text-xs">Tidak ada kelas pada filter ini.</p>}</div>
    <label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={draft.enabled} onChange={e=>change({enabled:e.target.checked})}/> Aktifkan BC</label>
    <div className="rounded-lg bg-slate-50 p-3 text-sm whitespace-pre-wrap break-words"><p className="mb-2 text-xs font-bold">Contoh preview (tanggal aktual mengikuti export guru)</p>{preview}</div>
    <div className="flex flex-wrap gap-2"><button type="button" className={primary} disabled={!draft.body.trim()||!draft.expires_on||!draft.class_ids.length} onClick={()=>void persist(draft,original)}>Simpan BC</button><button type="button" className={btn} onClick={reset}>Reset / BC baru</button></div>
   </fieldset>
   <div className="space-y-2 border-t pt-3"><h3 className="text-sm font-bold">Daftar BC & arsip</h3>{rows.map(b=><div key={b.id} className="rounded-lg border p-3 space-y-2"><div className="text-sm font-semibold break-words">{broadcastLabel(b)}</div><p className="text-xs">{b.class_ids?.length??0} kelas · Hingga {b.expires_on} · {!b.enabled?'Nonaktif':activeBroadcasts([b]).length?'Aktif':'Kedaluwarsa'}</p><div className="flex flex-wrap gap-2"><button type="button" disabled={busy||!loaded} className={btn} onClick={()=>edit(b)}>Edit / Detail</button><button type="button" disabled={busy||!loaded} className={btn} onClick={()=>edit(b,true)}>Duplikat</button><button type="button" disabled={busy||!loaded} className={btn} onClick={()=>void persist({body:b.body,expires_on:b.expires_on,class_ids:b.class_ids??[],enabled:!b.enabled},b,false)}>{b.enabled?'Nonaktifkan':'Aktifkan kembali'}</button></div></div>)}{loaded&&!rows.length&&<p className="text-xs">Belum ada BC.</p>}</div>
  </>}
 </section>;
}
