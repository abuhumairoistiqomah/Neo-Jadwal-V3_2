import React,{useState} from 'react';
import {T} from '../i18n/LanguageProvider';
/** Clipboard API copies WhatsApp formatting verbatim. Manual fallback for blocked clipboard. */
export function ExamBroadcastCopy({message}:{message:string}){
 const [result,setResult]=useState('');
 const [manual,setManual]=useState(false);
 return <div className="space-y-2 min-w-0"><button type="button" disabled={!message} className="rounded-xl border bg-white px-3 py-2 text-sm font-semibold disabled:opacity-50" onClick={async()=>{try{await navigator.clipboard.writeText(message);setResult('Pesan disalin');setManual(false);}catch{setResult('Gagal menyalin. Salin teks secara manual.');setManual(true);}}}><T>Copy ke WA</T></button>{result&&<p role="status" className="text-xs break-words"><T>{result}</T></p>}{manual&&<textarea readOnly rows={8} aria-label="WhatsApp broadcast" className="w-full rounded-lg border p-2 text-sm" value={message} onFocus={e=>e.target.select()}/>}</div>;
}
