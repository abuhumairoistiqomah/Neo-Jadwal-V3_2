import {validExamDate} from './examFoundation';

/** Calendar dates are ISO keys, not instants. Format labels without changing keys or timezone. */
const weekdays = {
 id: ['Minggu','Senin','Selasa','Rabu','Kamis','Jumat','Sabtu'],
 en: ['Sunday','Monday','Tuesday','Wednesday','Thursday','Friday','Saturday'],
 ar: ['الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت'],
} as const;
export function formatExamDate(date:string, language:'id'|'en'|'ar'='id'):string {
 if(!date || !validExamDate(date)) return date;
 const [year,month,day]=date.split('-');
 const weekday=new Date(`${date}T00:00:00Z`).getUTCDay();
 return `${weekdays[language][weekday]}, ${day}/${month}/${year}`;
}
