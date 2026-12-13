import type { ClassWeekMap } from './classWeek';
import type { EffectiveScheduleItem } from './effectiveSchedule';
import type { KalenderAkademikItem } from '../models';

export interface ParentRow {
  start: string; end: string; title: string; teachers: string[]; room: string;
  kind: 'lesson' | 'event' | 'break'; detail?: string; eventKey?: string; times?: string[];
}
export interface ParentDay { name: string; date: string; rows: ParentRow[] }
export interface ParentBreak { label: string; timeRange: string }
export interface ParentSchedule { className: string; days: ParentDay[]; temporary: boolean }
const clean = (s: string | undefined | null) => String(s ?? '').trim();
export function parentClock(s: string | undefined): string {
  const m = clean(s).match(/^([01]?\d|2[0-3])[:.]([0-5]\d)(?::[0-5]\d)?$/);
  return m ? `${m[1].padStart(2,'0')}:${m[2]}` : '';
}
const span = (start: string, end: string) => start && end && start < end ? `${start}–${end}` : 'Waktu belum ditentukan';
const valid = (row: ParentRow) => Boolean(row.start && row.end && row.start < row.end);
const distinct = (values: string[]) => [...new Set(values.map(clean).filter(Boolean))];

/** Presentation only: never resurrect master teachers, invent dismissal, or infer custom timings. */
export function buildParentSchedule(args: {
  className: string; days: {name: string; dateStr: string}[]; week: ClassWeekMap;
  temporary: boolean; teacherName: (name: string) => string; roomName: (room: string) => string;
  breaksForDay: (day: string) => ParentBreak[];
  includeItem?: (item: EffectiveScheduleItem, day: string) => boolean;
  calendarOnlyDay?: (date: string) => KalenderAkademikItem[];
}): ParentSchedule {
  return {className: args.className, temporary: args.temporary, days: args.days.map(day => {
    const raw: ParentRow[] = [];
    for (const cell of Object.values(args.week[day.name] ?? {})) {
      // Keep JP0 only when a real regular-class row exists; temporary classes never have Homeroom.
      if (args.temporary && cell.period === 0) continue;
      for (const item of cell.items) {
        if (args.includeItem && !args.includeItem(item,day.name)) continue;
        const start=parentClock(item.mulai), end=parentClock(item.selesai);
        if (!item.isActive) {
          const event=item.academicEvent;
          if (item.isSuppressedByAcademicCalendar && event) raw.push({start,end,title:clean(event.nama_kegiatan)||'Kegiatan sekolah',teachers:[],room:'',kind:'event',eventKey:event.id||`${event.nama_kegiatan}|${event.tipe}`});
          else raw.push({start,end,title:'Sesi ditiadakan',teachers:[],room:'',kind:'event'});
          continue;
        }
        const title=clean(item.mapel);
        if (!title) continue;
        raw.push({start,end,title,teachers:distinct((item.effectiveTeachers ?? []).map(args.teacherName)),room:item.ruangan ? clean(args.roomName(item.ruangan)) : '',kind:'lesson',detail:[item.incidentalType,item.incidentalReason].some(s=>clean(s).toLowerCase()==='pengayaan') ? 'Pengayaan' : undefined});
      }
    }
    // Calendar-only days may have no master rows at all. Do not fabricate clock times.
    if (!raw.length) for (const event of args.calendarOnlyDay?.(day.dateStr) ?? []) {
      raw.push({start:'',end:'',title:clean(event.nama_kegiatan)||'Kegiatan sekolah',teachers:[],room:'',kind:'event',eventKey:event.id,times:['Sepanjang hari (kalender)']});
    }
    // Deduplicate duplicate class rows without combining unlike subjects or different teams.
    const rows=raw.filter((r,i)=>raw.findIndex(x=>JSON.stringify(x)===JSON.stringify(r))===i);
    // Only insert school breaks between actual sessions; never overlay a custom lesson.
    if (!args.temporary && rows.some(r=>r.kind==='lesson')) {
      for (const b of args.breaksForDay(day.name)) {
        const [a,z]=b.timeRange.split(/\s*[-–]\s*/); const start=parentClock(a),end=parentClock(z);
        if (!start||!end||start>=end) continue;
        const between=rows.some(r=>valid(r)&&r.end<=start)&&rows.some(r=>valid(r)&&r.start>=end);
        const fridayKahfi=b.label.toLowerCase()==='al-kahfi'&&day.name==='Jumat'&&rows.some(r=>r.kind==='lesson'&&r.end===start)&&!rows.some(r=>r.kind==='event');
        if ((between||fridayKahfi)&&!rows.some(r=>valid(r)&&r.start<end&&start<r.end)) rows.push({start,end,title:b.label,teachers:[],room:'',kind:'break'});
      }
    }
    rows.sort((a,b)=>(a.start||'99:99').localeCompare(b.start||'99:99')||(a.end||'99:99').localeCompare(b.end||'99:99'));
    // Summarize a day with one calendar activity, preserving actual distinct ranges (not a fictitious continuous time).
    if (rows.length && !rows.some(r=>r.times) && rows.every(r=>r.kind==='event'&&r.eventKey&&r.eventKey===rows[0].eventKey)) {
      const intervals: ParentRow[]=[];
      for(const r of rows){const last=intervals[intervals.length-1];if(last&&valid(last)&&valid(r)&&r.start<=last.end){last.end=last.end>r.end?last.end:r.end;}else intervals.push({...r});}
      return {name:day.name,date:day.dateStr,rows:[{...rows[0],times:distinct(intervals.map(r=>span(r.start,r.end)))}]};
    }
    // Adjacent same-calendar slots may be merged, but not across intervening activities or gaps.
    const merged: ParentRow[]=[];
    for(const r of rows){const last=merged[merged.length-1];if(last&&r.kind==='event'&&last.kind==='event'&&r.eventKey&&r.eventKey===last.eventKey&&valid(last)&&valid(r)&&r.start<=last.end){last.end=last.end>r.end?last.end:r.end;}else merged.push({...r});}
    return {name:day.name,date:day.dateStr,rows:merged};
  })};
}
const escapeHtml=(s:string)=>s.replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]!));
const e=escapeHtml;
const dateLabel=(s:string)=>/^\d{4}-\d{2}-\d{2}$/.test(s)?new Intl.DateTimeFormat('id-ID',{day:'numeric',month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(s+'T12:00:00Z')):s;
export const PARENT_EXPORT_CSS=`
*{box-sizing:border-box}html,body{margin:0;padding:0;background:#fff;color:#172c43;font-family:Arial,Helvetica,sans-serif;-webkit-text-size-adjust:100%;color-scheme:light}body{width:100%}.parent-sheet{width:100%;max-width:360px;margin:0 auto;padding:14px 12px 12px;background:#fff;overflow-wrap:anywhere}header{border-bottom:3px solid #1d5273;padding:0 0 10px;margin:0 0 12px;text-align:center}.school{font-size:11px;font-weight:700;color:#24516c;line-height:1.35;letter-spacing:.25px}h1{font-size:17px;line-height:1.3;margin:6px 0 2px;color:#172c43}header h2{font-size:21px;line-height:1.2;margin:2px 0 6px}.range{font-size:13px;line-height:1.3;color:#364f61}.day{margin:0 0 12px;border:1px solid #b9cbd7;border-radius:8px;overflow:hidden}.day-head{background:#193f5c;color:#fff;padding:8px 10px}.day-head h2{font-size:17px;margin:0;line-height:1.25}.day-head p{font-size:13px;margin:2px 0 0;line-height:1.3}.entry{display:flex;align-items:flex-start;gap:8px;padding:8px 9px;border-top:1px solid #dce5eb;break-inside:avoid;page-break-inside:avoid}.entry:first-child{border-top:0}.when{flex:0 0 99px;min-width:0;color:#344b60;font-size:13px;line-height:1.4;font-weight:700;font-variant-numeric:tabular-nums}.what{flex:1;min-width:0}.subject{font-size:17px;font-weight:700;line-height:1.25}.meta{font-size:13px;line-height:1.35;margin-top:3px;color:#364f61}.break{background:#f1f5f7}.break .subject{font-size:14px;font-weight:400}.event{background:#fff5e3}.event .subject{color:#69400c}.empty{font-size:15px;padding:12px;color:#364f61}.note{font-size:12px;color:#40586a;line-height:1.4;margin:7px 0 0}footer{border-top:1px solid #b9cbd7;text-align:center;font-size:11px;color:#40586a;padding:9px 0 0;line-height:1.4} @media print{@page{size:A4 portrait;margin:12mm}html,body{width:auto!important;background:white!important}*{-webkit-print-color-adjust:exact;print-color-adjust:exact}.parent-sheet{width:100%;max-width:none;padding:0}header{break-after:avoid}.day{break-inside:avoid;page-break-inside:avoid;overflow:visible}.day-head{break-after:avoid}.entry{break-inside:avoid;padding:6px 9px}.day-head{padding:6px 10px}.when{flex-basis:120px}.subject{font-size:16px}footer{display:none}.note{break-inside:avoid}}
`;
export function renderParentScheduleHtml(schedule:ParentSchedule):string {
  const note=schedule.temporary?'Kelas sementara: hanya bagi siswa yang dijadwalkan mengikuti kegiatan.':'Waktu yang tercantum adalah waktu kegiatan. Jam penjemputan mengikuti pemberitahuan sekolah.';
  const dates=schedule.days.map(d=>d.date); const dateRange=dates.length ? dateLabel(dates[0])+(dates.length>1?` – ${dateLabel(dates[dates.length-1])}`:''):'Tidak ada tanggal aktif';
  return `<!doctype html><html lang="id"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${e(schedule.className)} - Jadwal kelas</title><style>${PARENT_EXPORT_CSS}</style></head><body><main class="parent-sheet"><header><div class="school">AL-WILDAN ISLAMIC SCHOOL 10 JAKARTA</div><h1>Jadwal Kelas</h1><h2>${e(schedule.className)}</h2><div class="range">${e(dateRange)} · WIB</div><p class="note">${e(note)}</p></header>${schedule.days.map(d=>`<section class="day"><div class="day-head"><h2>${e(d.name)}</h2><p>${e(dateLabel(d.date))}</p></div>${d.rows.length?d.rows.map(r=>`<div class="entry ${r.kind}"><div class="when">${(r.times||[span(r.start,r.end)]).map(t=>`<div>${e(t)}</div>`).join('')}</div><div class="what"><div class="subject">${e(r.title)}</div>${r.teachers.length?`<div class="meta">${e(r.teachers.join(' / '))}</div>`:r.kind==='lesson'?'<div class="meta">Guru belum tercantum</div>':''}${r.room?`<div class="meta">${e(r.room)}</div>`:''}${r.detail?`<div class="meta">${e(r.detail)}</div>`:''}</div></div>`).join(''):'<div class="empty">Tidak ada sesi tercantum.</div>'}</section>`).join('')}<footer>Academic Affairs Department · NEO JADWAL</footer></main></body></html>`;
}
