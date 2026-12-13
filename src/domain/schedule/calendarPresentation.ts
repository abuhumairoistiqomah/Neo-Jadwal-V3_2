/** Presentation only. Never derive attendance or dismissal from a display colour. */
export type CalendarTone = 'calendar' | 'holiday' | 'neutral';
export const SCHEDULE_PALETTE = {
 normal:{bg:'#EFF6FF',fg:'#173952'}, combined:{bg:'#DCFCE7',fg:'#166534'},
 badal:{bg:'#FEF9C3',fg:'#854D0E'}, incidental:{bg:'#FFF0DA',fg:'#9A3412'},
 calendar:{bg:'#EDE4FC',fg:'#6B21A8'}, holiday:{bg:'#FCE4E8',fg:'#9F1239'},
 break:{bg:'#F1F5F9',fg:'#475569'}, neutral:{bg:'#F8FAFC',fg:'#475569'},
} as const;
export type ScheduleTone = keyof typeof SCHEDULE_PALETTE;
export function calendarTone(type:unknown):CalendarTone {
 const key=String(type??'').trim().toLowerCase().replace(/\s+/g,' ');
 if(key==='libur'||key==='pulang cepat')return 'holiday';
 if(['kegiatan','agenda sekolah','ujian'].includes(key))return 'calendar';
 return 'neutral';
}
export function calendarCellVisual(type:unknown){
 const tone=calendarTone(type);
 const colors=tone==='holiday'?{desktop:'bg-pink-100 text-pink-950 border-l-2 border-l-pink-400 hover:bg-pink-200',mobile:'border-pink-300 bg-pink-100 text-pink-950 hover:bg-pink-200',teacherText:'text-pink-800',periodBadge:'border-pink-300 text-pink-800'}:tone==='calendar'?{desktop:'bg-purple-100 text-purple-950 border-l-2 border-l-purple-400 hover:bg-purple-200',mobile:'border-purple-300 bg-purple-100 text-purple-950 hover:bg-purple-200',teacherText:'text-purple-800',periodBadge:'border-purple-300 text-purple-800'}:{desktop:'bg-slate-50 text-slate-800 border-l-2 border-l-slate-300',mobile:'border-slate-200 bg-slate-50 text-slate-800',teacherText:'text-slate-600',periodBadge:'border-slate-200 text-slate-600'};
 return {...colors,label:String(type??'').trim()||'Kalender',legend:'Kalender Akademik'};
}
