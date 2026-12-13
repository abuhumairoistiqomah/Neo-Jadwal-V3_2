import React from 'react';
import { CalendarDays, ChevronLeft, ChevronRight } from 'lucide-react';
import { SCHOOL_DAYS } from '../../constants/schedule';
import { T, useLanguage } from '../../i18n/LanguageProvider';

export type ScheduleFocus = 'all' | typeof SCHOOL_DAYS[number];
export function ScheduleDayFocus({value,onChange,dates,today}:{value:ScheduleFocus;onChange:(value:ScheduleFocus)=>void;dates?:Readonly<Record<string,string>>;today?:string}) {
  const {t}=useLanguage();
  const index=SCHOOL_DAYS.findIndex(day=>day===value);
  const currentDay=dates&&today?SCHOOL_DAYS.find(day=>dates[day]===today):undefined;
  return <div className="neo-day-focus md:hidden" data-export-ignore="true">
    <div className="neo-day-focus-heading"><CalendarDays size={17} aria-hidden="true"/><strong><T>{'Tampilan hari'}</T></strong>
      {currentDay&&<button type="button" className="neo-day-today" onClick={()=>onChange(currentDay)}><T>{'Hari ini'}</T></button>}
    </div>
    <div className="neo-day-tabs" role="group" aria-label={t('Tampilan hari')}>
      <button type="button" aria-pressed={value==='all'} onClick={()=>onChange('all')}><T>{'Semua hari'}</T></button>
      {SCHOOL_DAYS.map(day=><button type="button" key={day} aria-pressed={value===day} onClick={()=>onChange(day)}>
        <T>{day}</T>{dates?.[day]&&<small>{dates[day].slice(8,10)}/{dates[day].slice(5,7)}</small>}
      </button>)}
    </div>
    {index>=0&&<div className="neo-day-step">
      <button type="button" disabled={index===0} aria-label={t('Hari sebelumnya')} onClick={()=>onChange(SCHOOL_DAYS[index-1])}><ChevronLeft size={18}/></button>
      <span aria-live="polite"><T>{SCHOOL_DAYS[index]}</T></span>
      <button type="button" disabled={index===SCHOOL_DAYS.length-1} aria-label={t('Hari berikutnya')} onClick={()=>onChange(SCHOOL_DAYS[index+1])}><ChevronRight size={18}/></button>
    </div>}
  </div>;
}
export function ScheduleScrollHint(){return <p className="neo-grid-hint hidden md:flex" data-export-ignore="true"><T>{'Geser tabel untuk melihat jadwal lengkap.'}</T></p>}
