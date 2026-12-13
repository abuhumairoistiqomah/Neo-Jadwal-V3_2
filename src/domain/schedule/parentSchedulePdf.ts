import {parentRowTone, type ParentDay, type ParentRow, type ParentSchedule} from './parentScheduleExport';
import {SCHEDULE_PALETTE} from './calendarPresentation';
import {PDF_HELVETICA_WIDTHS,PDF_HELVETICA_BOLD_WIDTHS} from './pdfBase14Metrics';

// Small ASCII PDF writer: standard Type1 fonts, selectable WinAnsi text and vector paths.
// Never silently replace unsupported glyphs; caller offers the existing PNG/print route.
export class UnsupportedPdfText extends Error {
 constructor(){super('PDF vektor belum mendukung beberapa karakter pada jadwal ini. Gunakan PDF raster atau Cetak HTML.');this.name='UnsupportedPdfText';}
}
const extra='€\u0081‚ƒ„…†‡ˆ‰Š‹Œ\u008dŽ\u008f\u0090‘’“”•–—˜™š›œ\u009džŸ';
function bytes(s:string):number[]{return Array.from(s.normalize('NFC').replace(/\s/g,' '),c=>{
 const code=c.charCodeAt(0);if(c.length===1&&((code>=32&&code<=126)||(code>=160&&code<=255)))return code;
 const i=extra.indexOf(c);if(i>=0&&code>=32&&!(code>=127&&code<=159))return i+128;
 throw new UnsupportedPdfText();
});}
const hex=(s:string)=>bytes(s).map(c=>c.toString(16).padStart(2,'0')).join('');
const width=(s:string,size:number,bold=false)=>bytes(s).reduce((a,b)=>a+(bold?PDF_HELVETICA_BOLD_WIDTHS[b]:PDF_HELVETICA_WIDTHS[b]),0)*size/1000;
const fmt=(n:number)=>String(Math.round(n*100)/100);
const color=(s:string)=>[1,3,5].map(i=>fmt(parseInt(s.slice(i,i+2),16)/255)).join(' ');
const date=(s:string)=>/^\d{4}-\d\d-\d\d$/.test(s)?new Intl.DateTimeFormat('id-ID',{day:'numeric',month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(s+'T12:00:00Z')):s;
const clock=(r:ParentRow)=>r.start&&r.end&&r.start<r.end?`${r.start}–${r.end}`:'Waktu belum ditentukan';
function wrap(s:string,max:number,size:number,bold=false):string[]{
 const out:string[]=[];let line='';
 for(const word of s.normalize('NFC').split(/\s+/).filter(Boolean)){
  if(width(line?line+' '+word:word,size,bold)<=max){line=line?line+' '+word:word;continue;}
  if(line){out.push(line);line='';}
  for(const ch of word){if(line&&width(line+ch,size,bold)>max){out.push(line);line='';}line+=ch;}
 }
 if(line)out.push(line);return out.length?out:[''];
}
export interface PdfTimetableRow {period?:number;start:string;end:string;label:string;cells:ParentRow[][]}
export interface PdfTimetableGroup {days:ParentDay[]; rows:PdfTimetableRow[]}
/** Friday gets a separate grid; actual custom times are separate rows, never relabelled to bell times. */
export function buildPdfTimetable(schedule:ParentSchedule):PdfTimetableGroup[]{
 const groups:ParentDay[][]=[];let batch:ParentDay[]=[];
 for(const d of schedule.days){if(d.name.toLowerCase()==='jumat'){if(batch.length){groups.push(batch);batch=[];}groups.push([d]);}else{batch.push(d);if(batch.length===4){groups.push(batch);batch=[];}}}if(batch.length)groups.push(batch);
 return groups.map(days=>{
  const map=new Map<string,PdfTimetableRow>();
  days.forEach((day,i)=>{
   const entries=day.tableRows??day.rows;
   for(const row of entries){
    const key=row.times?.length?`explicit|${row.times.join('|')}|${row.period??''}`:`${row.period??''}|${row.start}|${row.end}|${row.kind==='break'?row.title:''}`;
    if(!map.has(key))map.set(key,{period:row.period,start:row.start,end:row.end,label:row.times?.join(' / ')??clock(row),cells:days.map(()=>[])});
    map.get(key)!.cells[i].push(row);
   }
  });
  const rows=[...map.values()].sort((a,b)=>(a.start||'99:99').localeCompare(b.start||'99:99')||(a.period??99)-(b.period??99)||a.end.localeCompare(b.end));
  if(!rows.length)rows.push({start:'',end:'',label:'—',cells:days.map(()=>[])});
  return {days,rows};
 });
}
interface Line {s:string;size:number;bold:boolean;fg:string}
interface Cell {lines:Line[];bg:string;key?:string}
const border='#C7D4DE', navy='#173952', ink='#172F43';
function cellFor(rows:ParentRow[],w:number):Cell{
 if(!rows.length)return {lines:[{s:'—',size:10,bold:false,fg:'#64748B'}],bg:'#FFFFFF'};
 const tones=rows.map(parentRowTone),tone=tones.every(t=>t===tones[0])?tones[0]:'neutral',palette=SCHEDULE_PALETTE[tone];
 const lines:Line[]=[];
 const add=(s:string,size:number,bold=false,fg:string=palette.fg)=>{for(const part of wrap(s,w-12,size,bold))lines.push({s:part,size,bold,fg});};
 rows.forEach((r,i)=>{if(i)lines.push({s:'',size:4,bold:false,fg:ink});add(r.title,11,true);if(r.teachers.length)add(r.teachers.join(' / '),9,false,ink);else if(r.kind==='lesson')add('Guru belum tercantum',9,false,ink);if(r.room)add(r.room,9,false,ink);if(r.detail)add(r.detail,9);if(r.calendarType)add(r.calendarType,9);});
 const r=rows[0];const key=rows.length===1&&!r.times&&r.start&&r.end&&r.start<r.end&&r.kind!=='break'&&(r.kind!=='event'||r.eventKey)?JSON.stringify([r.kind,r.title,r.teachers,r.room,r.detail,r.calendarType,r.eventKey,tone]):undefined;
 return {lines,bg:palette.bg,key};
}
const lineHeight=(l:Line)=>l.size+2;
const contentHeight=(c:Cell)=>c.lines.reduce((n,l)=>n+lineHeight(l),0);
/** Direct, dependency-free PDF bytes. No DOM, no print popup, no raster schedule. */
export function renderParentSchedulePdf(schedule:ParentSchedule):Uint8Array{
 if(!schedule.days.length)throw Error('Tidak ada tanggal aktif untuk export PDF.');
 const landscape=schedule.days.length>=3, W=landscape?841.89:595.28,H=landscape?595.28:841.89;
 const margin=26,bottom=H-62,tableW=W-margin*2,labelW=100;let y=0;let ops:string[]=[];const pages:string[]=[];
 const rect=(x:number,t:number,w:number,h:number,bg:string,stroke=border)=>ops.push(`${color(bg)} rg ${color(stroke)} RG 0.5 w ${fmt(x)} ${fmt(H-t-h)} ${fmt(w)} ${fmt(h)} re B`);
 const text=(x:number,t:number,s:string,size:number,bold=false,fg=ink)=>ops.push(`BT /${bold?'F2':'F1'} ${size} Tf ${color(fg)} rg 1 0 0 1 ${fmt(x)} ${fmt(H-t-size)} Tm <${hex(s)}> Tj ET`);
 const centered=(x:number,t:number,w:number,s:string,size:number,bold=false,fg=ink)=>text(x+(w-width(s,size,bold))/2,t,s,size,bold,fg);
 const note=schedule.temporary?'Kelas sementara: hanya bagi siswa yang dijadwalkan mengikuti kegiatan.':'Waktu tercantum adalah waktu kegiatan. Jam penjemputan mengikuti pemberitahuan sekolah.';
 const finish=()=>{if(!ops.length)return;rect(margin,H-56,tableW,.4,border,border);text(margin,H-51,'Ungu: Kegiatan / Ujian    Merah muda: Libur / Pulang Cepat    Oranye muda: Insidental',8,false,'#475569');for(const [i,l] of wrap(note,tableW,8).entries())text(margin,H-40+i*10,l,8,false,'#475569');text(margin,H-19,'Academic Affairs Department · NEO JADWAL',8,false,'#475569');const page=`Halaman ${pages.length+1}`;text(W-margin-width(page,8),H-19,page,8,false,'#475569');pages.push(ops.join('\n'));ops=[];};
 const start=()=>{finish();y=margin;rect(margin,y,4,47,navy,navy);text(margin+13,y,'AL-WILDAN ISLAMIC SCHOOL 10 JAKARTA',10,true,navy);y+=15;for(const l of wrap(`Jadwal Kelas | ${schedule.className}`,tableW-18,18,true)){text(margin+13,y,l,18,true,ink);y+=21;}const first=schedule.days[0].date,last=schedule.days[schedule.days.length-1].date;text(margin+13,y,`${date(first)}${last===first?'':` – ${date(last)}`} · WIB`,10,false,'#435B6B');y+=18;};
 const drawCell=(x:number,t:number,w:number,h:number,c:Cell)=>{rect(x,t,w,h,c.bg);let yy=t+(h-contentHeight(c))/2;for(const l of c.lines){centered(x,yy,w,l.s,l.size,l.bold,l.fg);yy+=lineHeight(l);}};
 start();
 for(const group of buildPdfTimetable(schedule)){
  // Weekly Friday has its own horizontal timetable with the different bell schedule.
  if(landscape&&group.days.length===1&&group.days[0].name.toLowerCase()==='jumat'){
   const safe=Array.from({length:Math.ceil(group.rows.length/6)},(_,i)=>group.rows.slice(i*6,i*6+6)).every(rs=>{
     const cw=tableW/rs.length;return Math.max(32,...rs.map(r=>contentHeight(cellFor(r.cells[0],cw))+6))+Math.max(27,...rs.map(r=>wrap(r.label,cw-10,9).length*11+(r.period!==undefined?12:0)+8))+25<=bottom-100;
   });
   if(safe){
   for(let k=0;k<group.rows.length;k+=6){
    const rs=group.rows.slice(k,k+6);const cw=tableW/rs.length;
    const cells=rs.map(r=>cellFor(r.cells[0],cw));
    const hh=rs.map(r=>({bg:navy,lines:[...(r.period!==undefined?[{s:`JP ${r.period}`,size:10,bold:true,fg:'#FFFFFF'}]:[]),...wrap(r.label,cw-10,9).map(s=>({s,size:9,bold:false,fg:'#FFFFFF'}))]}));
    const headH=Math.max(27,...hh.map(c=>contentHeight(c)+8));
    const cellH=Math.max(32,...cells.map(c=>contentHeight(c)+6));
    if(y+headH+cellH+24>bottom)start();
    text(margin,y,`${group.days[0].name.toUpperCase()}, ${date(group.days[0].date)}${k?' (lanjutan)':''}`,11,true,navy);y+=17;
    hh.forEach((c,i)=>drawCell(margin+i*cw,y,cw,headH,c));y+=headH;
    for(let i=0;i<cells.length;){let j=i+1;while(j<cells.length&&cells[i].key&&cells[i].key===cells[j].key&&rs[j-1].end&&rs[j-1].end===rs[j].start)j++;drawCell(margin+i*cw,y,cw*(j-i),cellH,cells[i]);i=j;}y+=cellH+8;
   }
   continue;
   }
  }
  const cw=(tableW-labelW)/group.days.length;
  const header=()=>{const h=32;rect(margin,y,labelW,h,navy,navy);centered(margin,y+9,labelW,'JP / Waktu',11,true,'#FFFFFF');group.days.forEach((d,i)=>{const x=margin+labelW+i*cw;rect(x,y,cw,h,navy,navy);centered(x,y+3,cw,d.name,11,true,'#FFFFFF');centered(x,y+17,cw,date(d.date),9,false,'#FFFFFF');});y+=h;};
  type Measured={row:PdfTimetableRow;cells:Cell[];height:number;left:Cell};
  const measured:Measured[]=[];
  for(const row of group.rows){
   const cells=row.cells.map(rs=>cellFor(rs,cw));const left:Cell={bg:'#F2F6F8',lines:[...(row.period!==undefined?[{s:`JP ${row.period}`,size:10,bold:true,fg:navy}]:[]),...wrap(row.label,labelW-12,9).map(s=>({s,size:9,bold:false,fg:'#435B6B'}))]};
   // Very long names or multiple simultaneous items: paginate cell content rather than shrink or clip.
   const maxLineHeight=H-200;let chunks:Cell[][]=[];let pending=cells.map(c=>({...c,lines:[...c.lines]}));
   do{const chunk=pending.map(c=>{let h=0,n=0;while(n<c.lines.length&&h+lineHeight(c.lines[n])<=maxLineHeight){h+=lineHeight(c.lines[n++]);}const lines=c.lines.splice(0,n);return {...c,key:undefined,lines};});chunks.push(chunk);}while(pending.some(c=>c.lines.length));
   if(chunks.length===1)chunks=[cells];
   for(let k=0;k<chunks.length;k++){const l=k?{...left,lines:[...left.lines,{s:'(lanjutan)',size:9,bold:false,fg:navy}]}:left;const cs=chunks[k];measured.push({row,cells:cs,left:l,height:Math.max(24,contentHeight(l)+6,...cs.map(c=>contentHeight(c)+6))});}
  }
  let offset=0;
  while(offset<measured.length){
   if(y+32+measured[offset].height>bottom)start();header();
   let end=offset,h=0;while(end<measured.length&&y+h+measured[end].height<=bottom){h+=measured[end].height;end++;}
   if(end===offset)throw Error('Isi sel PDF terlalu panjang untuk satu halaman.');
   const slice=measured.slice(offset,end);const tops=[y];slice.forEach(r=>tops.push(tops[tops.length-1]+r.height));
   slice.forEach((r,i)=>drawCell(margin,tops[i],labelW,r.height,r.left));
   // Merge only identical sessions with continuous actual time, and never across a page/break.
   group.days.forEach((_,c)=>{for(let i=0;i<slice.length;){const item=slice[i].cells[c];let j=i+1;while(j<slice.length&&item.key&&item.key===slice[j].cells[c].key&&slice[j-1].row.end&&slice[j-1].row.end===slice[j].row.start)j++;drawCell(margin+labelW+c*cw,tops[i],cw,tops[j]-tops[i],item);i=j;}});
   y+=h+8;offset=end;if(offset<measured.length)start();
  }
 }
 finish();
 // PDF uses standard fonts whose metrics are part of the PDF specification.
 // All stream content is ASCII (text encoded as WinAnsi hex), so byte offsets equal string offsets.
 const objs:string[]=['<< /Type /Catalog /Pages 2 0 R >>','', '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>'];
 const kids:string[]=[];for(const stream of pages){const id=objs.length+1;kids.push(`${id} 0 R`);objs.push(`<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${fmt(W)} ${fmt(H)}] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents ${id+1} 0 R >>`,`<< /Length ${stream.length} >>\nstream\n${stream}\nendstream`);}
 objs[1]=`<< /Type /Pages /Count ${pages.length} /Kids [${kids.join(' ')}] >>`;
 return serializePdf(objs);
}
function serializePdf(objs:string[]):Uint8Array {
 let pdf='%PDF-1.4\n';const offsets=[0];objs.forEach((o,i)=>{offsets.push(pdf.length);pdf+=`${i+1} 0 obj\n${o}\nendobj\n`;});const xref=pdf.length;pdf+=`xref\n0 ${offsets.length}\n0000000000 65535 f \n${offsets.slice(1).map(n=>`${String(n).padStart(10,'0')} 00000 n \n`).join('')}trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
 return new TextEncoder().encode(pdf);
}

/** Unicode fallback: PDF document containing one raster page per supplied image.
 * The image is encoded directly (no second JPEG compression in the PDF writer).
 * Latin/WinAnsi timetables always take the selectable vector path instead.
 */
export function renderParentRasterPdf(images:{jpeg:Uint8Array;width:number;height:number}[]):Uint8Array {
 if(!images.length)throw Error('Tidak ada halaman PDF.');
 const W=595.28,H=841.89,m=18;const objs=['<< /Type /Catalog /Pages 2 0 R >>',''];const kids:string[]=[];
 for(const image of images){
  if(!Number.isInteger(image.width)||!Number.isInteger(image.height)||image.width<=0||image.height<=0||image.jpeg[0]!==255||image.jpeg[1]!==216)throw Error('Data halaman PDF tidak valid.');
  const id=objs.length+1;kids.push(`${id} 0 R`);
  const scale=Math.min((W-2*m)/image.width,(H-2*m)/image.height),w=image.width*scale,h=image.height*scale;
  const stream=`q ${fmt(w)} 0 0 ${fmt(h)} ${fmt((W-w)/2)} ${fmt(H-m-h)} cm /Im1 Do Q`;
  let data='';for(const b of image.jpeg)data+=b.toString(16).padStart(2,'0');data+='>';
  objs.push(`<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${W} ${H}] /Resources << /XObject << /Im1 ${id+2} 0 R >> >> /Contents ${id+1} 0 R >>`,`<< /Length ${stream.length} >>\nstream\n${stream}\nendstream`,`<< /Type /XObject /Subtype /Image /Width ${image.width} /Height ${image.height} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter [/ASCIIHexDecode /DCTDecode] /Length ${data.length} >>\nstream\n${data}\nendstream`);
 }
 objs[1]=`<< /Type /Pages /Count ${kids.length} /Kids [${kids.join(' ')}] >>`;return serializePdf(objs);
}
