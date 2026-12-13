import { renderParentSchedulePdf, renderParentRasterPdf, UnsupportedPdfText } from '../../domain/schedule/parentSchedulePdf';
import { renderParentScheduleHtml, parentExportLayout, parentRasterScale, type ParentSchedule } from '../../domain/schedule/parentScheduleExport';

/** HTML is isolated from app CSS, themes, screen widths and external fonts. */
function parentFrame(schedule: ParentSchedule): HTMLIFrameElement {
  const frame=document.createElement('iframe');
  frame.title='Jadwal kelas untuk orang tua'; frame.tabIndex=-1;
  Object.assign(frame.style,{position:'fixed',left:'-10000px',top:'0',width:`${parentExportLayout(schedule.days.length).width}px`,height:'1px',border:'0',pointerEvents:'none'});
  document.body.appendChild(frame);
  const doc=frame.contentDocument;
  if(!doc){frame.remove();throw Error('Dokumen jadwal tidak dapat dibuat.');}
  doc.open();doc.write(renderParentScheduleHtml(schedule));doc.close();
  doc.documentElement.style.overflow="hidden";
  return frame;
}
async function rasterizeParentSchedule(schedule:ParentSchedule):Promise<HTMLCanvasElement>{
  const {width}=parentExportLayout(schedule.days.length);
  const frame=parentFrame(schedule);
  try{
    const doc=frame.contentDocument!;const root=doc.querySelector<HTMLElement>('.parent-sheet');
    if(!root)throw Error('Layout jadwal tidak tersedia.');
    if(doc.fonts?.ready)await doc.fonts.ready;
    const height=Math.ceil(root.getBoundingClientRect().height);
    frame.style.height=`${height}px`;
    // Adaptive fixed width, bounded raster area; daily export is always available.
    const scale=parentRasterScale(width,height);
    const html2canvas=(await import('html2canvas')).default;
    const canvas=await html2canvas(root,{scale,width,height,windowWidth:width,windowHeight:height,backgroundColor:'#ffffff',logging:false,scrollX:0,scrollY:0});
    return canvas;
  }finally{frame.remove();}
}
export async function createParentSchedulePng(schedule:ParentSchedule,filename:string):Promise<File>{
  const canvas=await rasterizeParentSchedule(schedule);
  try{const blob=await new Promise<Blob>((resolve,reject)=>canvas.toBlob(b=>b?resolve(b):reject(Error('PNG tidak dapat dibuat.')),'image/png'));return new File([blob],filename,{type:'image/png'});}
  finally{canvas.width=0;canvas.height=0;}
}
export function downloadParentFile(file:File):void{
  const url=URL.createObjectURL(file);const a=document.createElement('a');a.href=url;a.download=file.name;document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),60000);
}
export const downloadParentPngFile=downloadParentFile;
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

/** Generate document bytes directly, with no print dialog. */
function pdfFile(data:Uint8Array,filename:string):File{
  const buffer=new ArrayBuffer(data.byteLength);new Uint8Array(buffer).set(data);
  return new File([buffer],filename,{type:'application/pdf'});
}
async function rasterUnicodePdf(schedule:ParentSchedule):Promise<Uint8Array>{
  const images:{jpeg:Uint8Array;width:number;height:number}[]=[];
  // Use one day at a time, splitting tall schedules between complete entries.
  // Avoid making a long narrow week into one unreadably tiny PDF image.
  const render=async(day:ParentSchedule['days'][number]):Promise<void>=>{
    const canvas=await rasterizeParentSchedule({...schedule,days:[day]});
    try{
      if(canvas.height/canvas.width>1.42&&day.rows.length>1){
        const middle=Math.ceil(day.rows.length/2);
        canvas.width=0;canvas.height=0;
        await render({...day,rows:day.rows.slice(0,middle)});
        await render({...day,rows:day.rows.slice(middle)});return;
      }
      const width=canvas.width,height=canvas.height;
      const blob=await new Promise<Blob>((resolve,reject)=>canvas.toBlob(b=>b?resolve(b):reject(Error('Halaman PDF tidak dapat dibuat.')),'image/jpeg',0.96));
      images.push({jpeg:new Uint8Array(await blob.arrayBuffer()),width,height});
    }finally{canvas.width=0;canvas.height=0;}
  };
  for(const day of schedule.days)await render(day);
  return renderParentRasterPdf(images);
}
export async function createParentSchedulePdf(schedule:ParentSchedule,filename:string):Promise<File>{
  const stem=filename.replace(/\.(?:png|pdf)$/i,'');
  try{return pdfFile(renderParentSchedulePdf(schedule),stem+'.pdf');}
  catch(e){if(!(e instanceof UnsupportedPdfText))throw e;
    // Preserve text visually for unsupported scripts; still share as a PDF document.
    return pdfFile(await rasterUnicodePdf(schedule),stem+'_raster.pdf');}
}
export async function createParentBroadcastFile(schedule:ParentSchedule,filename:string):Promise<File>{
  return createParentSchedulePdf(schedule,filename);
}
