/** Versioned self-report vocabulary; no diagnostic inference. */
export type HealthAnswers = Record<string,string|string[]>;
export type LeaveHealthKind = ''|'SICK'|'NON_SICK';
export const healthQuestions = [
 ['q1','Keluhan utama',['Demam','Batuk','Flu/Pilek','Sakit kepala','Pusing','Sakit tenggorokan','Gangguan pencernaan','Nyeri/pegal pada tubuh','Lemas/kelelahan','Cedera','Lainnya'],true],
 ['q2','Sejak kapan keluhan dirasakan?',['Hari ini','1 hari yang lalu','2–3 hari yang lalu','Lebih dari 3 hari']],
 ['q3','Tingkat kondisi saat ini',['Ringan','Sedang','Berat','Sangat berat']],
 ['q4','Pengaruh terhadap kemampuan mengajar',['Tidak','Sedikit','Cukup mengganggu','Sangat mengganggu']],
 ['q5','Potensi menular',['Tidak','Ya','Tidak yakin']],
 ['q6','Pengaruh terhadap aktivitas sehari-hari',['Tidak','Sedikit','Cukup memengaruhi','Sangat memengaruhi']],
 ['q7','Sudah diperiksa tenaga medis?',['Sudah','Belum']],
 ['q8','Penanganan yang dilakukan',['Beristirahat','Mengonsumsi obat','Berkonsultasi dengan tenaga medis','Melakukan pemeriksaan kesehatan','Belum melakukan penanganan','Lainnya'],true],
 ['q9','Perkembangan kondisi',['Mulai membaik','Relatif sama','Semakin memburuk','Belum dapat dipastikan']],
 ['q10','Rencana tindak lanjut',['Beristirahat di rumah','Melanjutkan pengobatan','Melakukan pemeriksaan kepada tenaga medis','Melakukan pemeriksaan lanjutan','Memantau perkembangan kondisi kesehatan','Lainnya'],true],
 ['q11','Perkiraan kembali mengajar',['Hari ini, setelah JP izin selesai','Hari kerja berikutnya','Dalam 2–3 hari','Lebih dari 3 hari','Belum dapat dipastikan']],
 ['q12','Kebutuhan tindak lanjut khusus (opsional)',[]],
 ['q13','Domisili saat ini',['Jakarta Pusat','Jakarta Utara','Jakarta Barat','Jakarta Selatan','Jakarta Timur','Kepulauan Seribu','Depok','Bekasi','Tangerang','Tangerang Selatan','Bogor','Lainnya']],
 ['q14','Moda transportasi menuju sekolah',['Jalan kaki','Sepeda','Sepeda motor','Mobil pribadi','Ojek online','Taksi online','Angkutan umum/angkot','Bus/TransJakarta','KRL/Commuter Line','MRT/LRT','Diantar oleh orang lain','Lainnya'],true],
 ['q15','Dengan siapa Anda tinggal?',['Sendiri','Bersama keluarga','Bersama teman/rekan kerja','Lainnya','Tidak ingin menjawab']],
 ['q16','Durasi perjalanan menuju sekolah',['Kurang dari 15 menit','15–30 menit','31–60 menit','61–90 menit','Lebih dari 90 menit']],
 ['q17','Ketersediaan bantuan jika kondisi memburuk',['Ya, tersedia','Ada, tetapi tidak selalu tersedia','Tidak ada','Tidak yakin','Tidak ingin menjawab']],
] as const;
export function validHealth(a:HealthAnswers):boolean {
 return healthQuestions.every(([key,,opts,multi])=>{
  const v=a[key]; if(key==='q12') return v===undefined||typeof v==='string';
  const values=multi?(Array.isArray(v)?v:[]):typeof v==='string'?[v]:[];
  return values.length>0 && values.every(x=>(opts as readonly string[]).includes(x)) && new Set(values).size===values.length && (!values.includes('Lainnya')||typeof a[key+'_other']==='string'&&String(a[key+'_other']).trim().length>0) && !(key==='q8'&&values.includes('Belum melakukan penanganan')&&values.length>1);
 }) && (a.q7!=='Sudah'||(typeof a.facility==='string'&&!!a.facility.trim()&&typeof a.exam_date==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(a.exam_date)));
}
export function cleanHealth(a:HealthAnswers):HealthAnswers {
 const out:HealthAnswers={}; for(const [key] of healthQuestions){const v=a[key]; if(v!==undefined)out[key]=v; if((Array.isArray(v)?v.includes('Lainnya'):v==='Lainnya')&&a[key+'_other'])out[key+'_other']=a[key+'_other'];} if(a.q7==='Sudah'){if(a.facility)out.facility=a.facility;if(a.exam_date)out.exam_date=a.exam_date;}return out;
}
export const healthTemplate= 'TEACHER HEALTH SELF-ASSESSMENT\nNama:\nTanggal izin:\n\n'+healthQuestions.map(([key,label,opts,multi])=>`${key.slice(1)}. ${label}${multi?' (boleh lebih dari satu)':''}\n${opts.length?opts.join(' / ')+'\n':''}Jawaban:${key==='q7'?'\nJika sudah, nama fasilitas:\nTanggal pemeriksaan:':''}`).join('\n\n');
export function healthNarrative(a:HealthAnswers):string {
 const s=(key:string)=>{const v=a[key]; const items=Array.isArray(v)?v:typeof v==='string'?[v]:[];return items.map(x=>x==='Lainnya'?String(a[key+'_other']||'Lainnya'):x).join(', ');};
 return [
 'A. KONDISI KESEHATAN',`Saya mengalami keluhan berupa ${s('q1')}. Keluhan mulai dirasakan: ${s('q2')}. Tingkat kondisi yang saya rasakan: ${s('q3')}. Pengaruh terhadap kemampuan mengajar: ${s('q4')}; terhadap aktivitas sehari-hari: ${s('q6')}. Potensi menular menurut penilaian saya: ${s('q5')}.`,
 'B. PENANGANAN',a.q7==='Sudah'?`Saya telah diperiksa di ${a.facility} pada ${a.exam_date}.`:'Saya belum diperiksa tenaga medis.',`Penanganan yang saya lakukan: ${s('q8')}.`,
 'C. PEMULIHAN',`Perkembangan kondisi saya: ${s('q9')}. Saya berencana ${s('q10')}. Perkiraan kembali mengajar: ${s('q11')}.`, ...(s('q12')?[`Kebutuhan tambahan: ${s('q12')}`]:[]),
 'D. DOMISILI DAN MOBILITAS',`Saya berdomisili di ${s('q13')}. Moda perjalanan ke sekolah: ${s('q14')}; durasi ${s('q16')}. Kondisi tempat tinggal: ${s('q15')}. Ketersediaan bantuan: ${s('q17')}.`
 ].join('\n');
}
export function jakartaDayHour(now=new Date()){const p=new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Jakarta',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',hourCycle:'h23'}).formatToParts(now);const get=(k:string)=>p.find(x=>x.type===k)?.value||'';return {day:`${get('year')}-${get('month')}-${get('day')}`,hour:Number(get('hour'))};}
