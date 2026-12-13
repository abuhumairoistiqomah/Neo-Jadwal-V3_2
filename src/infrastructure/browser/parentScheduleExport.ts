import { renderParentScheduleHtml, type ParentSchedule } from '../../domain/schedule/parentScheduleExport';

/** HTML is isolated from app CSS, themes, screen widths and external fonts. */
function parentFrame(schedule: ParentSchedule): HTMLIFrameElement {
  const frame=document.createElement('iframe');
  frame.title='Jadwal kelas untuk orang tua'; frame.tabIndex=-1;
  Object.assign(frame.style,{position:'fixed',left:'-10000px',top:'0',width:'360px',height:'1px',border:'0',pointerEvents:'none'});
  document.body.appendChild(frame);
  const doc=frame.contentDocument;
  if(!doc){frame.remove();throw Error('Dokumen jadwal tidak dapat dibuat.');}
  doc.open();doc.write(renderParentScheduleHtml(schedule));doc.close();
  doc.documentElement.style.overflow="hidden";
  return frame;
}
export async function createParentSchedulePng(schedule:ParentSchedule,filename:string):Promise<File>{
  const frame=parentFrame(schedule);
  try{
    const doc=frame.contentDocument!;const root=doc.querySelector<HTMLElement>('.parent-sheet');
    if(!root)throw Error('Layout jadwal tidak tersedia.');
    if(doc.fonts?.ready)await doc.fonts.ready;
    const height=Math.ceil(root.getBoundingClientRect().height);
    frame.style.height=`${height}px`;
    // Keep fixed 1080px width, bound the raster area; daily export is always available.
    if(height*3>8192||1080*height*3>14_000_000)throw Error('Jadwal terlalu panjang untuk satu gambar. Pilih satu hari atau Cetak / PDF.');
    const html2canvas=(await import('html2canvas')).default;
    const canvas=await html2canvas(root,{scale:3,width:360,height,windowWidth:360,windowHeight:height,backgroundColor:'#ffffff',logging:false,scrollX:0,scrollY:0});
    const blob=await new Promise<Blob>((resolve,reject)=>canvas.toBlob(b=>b?resolve(b):reject(Error('PNG tidak dapat dibuat.')),'image/png'));
    return new File([blob],filename,{type:'image/png'});
  }finally{frame.remove();}
}
export function downloadParentPngFile(file:File):void{
  const url=URL.createObjectURL(file);const a=document.createElement('a');a.href=url;a.download=file.name;document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),60000);
}
export async function downloadParentSchedulePng(schedule:ParentSchedule,filename:string):Promise<void>{
  downloadParentPngFile(await createParentSchedulePng(schedule,filename));
}
/** Native print pipeline keeps text selectable; user chooses Save as PDF or printer. */
export function printParentSchedule(schedule:ParentSchedule):void{
  // Open synchronously from the click, before any asynchronous operation (mobile popup policies).
  const w=window.open('','_blank');if(!w)throw Error('Izinkan popup untuk membuka halaman cetak.');
  w.opener=null;w.document.open();w.document.write(renderParentScheduleHtml(schedule));w.document.close();
  const button=w.document.createElement('button');button.textContent='Cetak / Simpan sebagai PDF';
  const style=w.document.createElement('style');style.textContent='@media print{.print-action{display:none!important}} .print-action{display:block;margin:12px auto;padding:12px 18px;border:1px solid #193f5c;border-radius:6px;color:white;background:#193f5c;font: bold 15px Arial;cursor:pointer}';w.document.head.appendChild(style);button.className='print-action';button.onclick=()=>w.print();w.document.body.prepend(button);
  w.focus();
}
