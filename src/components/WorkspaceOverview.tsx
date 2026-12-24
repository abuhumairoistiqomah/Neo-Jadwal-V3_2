import React, { useEffect, useMemo, useState } from 'react';
import { ArrowRight, CalendarDays, ClipboardCheck, Clock, FileWarning, UserPlus, Users, AlertTriangle, BookOpen, BarChart3, Bell } from 'lucide-react';
import type { ActivePage, LogIzinItem, Teacher } from '../domain/models';
import { managementWorkspaceSummary, pickWorkspaceLesson, schoolClockMinutes, summarizeTeacherWorkspace, type WorkspaceLesson } from '../domain/schedule/workspaceOverview';
import { T, useLanguage } from '../i18n/LanguageProvider';
import { localeIntl } from '../i18n/translations';

type Glyph = typeof CalendarDays;
function Metric({ icon: Icon, label, value, hint, tone = 'navy', onClick }: {icon:Glyph; label:string;value:number;hint:string;tone?:string;onClick?:()=>void}) {
  const {t,language}=useLanguage();
  const content=<><div className="neo-metric-top"><span className="neo-metric-icon"><Icon size={19} aria-hidden="true"/></span><span>{t(label)}</span></div><strong className="neo-metric-number">{value.toLocaleString(localeIntl(language))}</strong><span className="neo-metric-hint">{t(hint)}</span></>;
  return onClick?<button type="button" onClick={onClick} className={`neo-metric neo-tone-${tone} neo-metric-button`} data-zero={value===0||undefined}>{content}</button>:<div className={`neo-metric neo-tone-${tone}`} data-zero={value===0||undefined}>{content}</div>;
}
function Workflow({ icon: Icon, label, description, onClick, count }: {icon:Glyph;label:string;description:string;onClick:()=>void;count?:number}) {
  const {t,language}=useLanguage();
  return <button type="button" onClick={onClick} className="neo-workflow"><span className="neo-workflow-icon"><Icon size={19} aria-hidden="true"/></span><span className="neo-workflow-copy"><strong>{t(label)}</strong><small>{t(description)}</small></span>{count!==undefined&&<span className="neo-workflow-count">{count.toLocaleString(localeIntl(language))}</span>}<ArrowRight size={16} aria-hidden="true" className="neo-workflow-arrow"/></button>;
}
export function ManagementWorkspace({teachers,logs,schoolToday,onNavigate,onSelectTeacher}:{teachers:Teacher[];logs:LogIzinItem[];schoolToday:string;onNavigate:(page:ActivePage)=>void;onSelectTeacher:(name:string)=>void}) {
  const {t,language}=useLanguage();
  const summary=useMemo(()=>managementWorkspaceSummary(teachers,logs,schoolToday),[teachers,logs,schoolToday]);
  const number=(value:number)=>value.toLocaleString(localeIntl(language));
  return <section className="neo-workspace" aria-labelledby="neo-management-title">
    <div className="neo-section-heading"><div><h2 id="neo-management-title"><T>{'Ringkasan operasional'}</T></h2><p><T>{'Berdasarkan snapshot jadwal yang dimuat, bukan data absensi fisik.'}</T></p></div><span className="neo-date-chip"><CalendarDays size={15} aria-hidden="true"/>{schoolToday}</span></div>
    <div className="neo-metric-grid">
      <Metric icon={Users} label="Direktori guru" value={summary.directoryCount} hint="Entri master, termasuk placeholder"/>
      <Metric icon={UserPlus} label="Badal terisi" value={summary.assignedCount} hint="Baris kelas / JP hari ini" tone="success" onClick={()=>onNavigate('log-pengganti')}/>
      <Metric icon={AlertTriangle} label="Badal menunggu" value={summary.waitingCount} hint="Baris WAITING hari ini" tone="danger" onClick={()=>onNavigate('approved-leave-list')}/>
      <Metric icon={FileWarning} label="Tugas belum lengkap" value={summary.missingToday} hint="Antrean tugas hari ini" tone="warning" onClick={()=>onNavigate('action-center')}/>
    </div>
    <div className="neo-workspace-columns">
      <section className="neo-panel" aria-labelledby="neo-coverage-heading">
        <div className="neo-panel-heading"><div><h3 id="neo-coverage-heading"><T>{'Cakupan Badal hari ini'}</T></h3><p><T>{'Satuan: baris coverage, bukan jumlah guru atau sesi.'}</T></p></div><strong className="neo-total">{number(summary.coverageCount)}</strong></div>
        <div className="neo-coverage-bar" role="img" aria-label={`${t('Badal terisi')}: ${summary.assignedCount}; ${t('Badal menunggu')}: ${summary.waitingCount}; ${t('Status lainnya')}: ${summary.otherCount}`}>
          {summary.coverageCount>0&&<>{summary.assignedCount>0&&<span className="neo-bar-assigned" style={{flex:summary.assignedCount}}/>}{summary.waitingCount>0&&<span className="neo-bar-waiting" style={{flex:summary.waitingCount}}/>}{summary.otherCount>0&&<span className="neo-bar-other" style={{flex:summary.otherCount}}/>}</>}
        </div>
        <div className="neo-coverage-legend">{([{key:'assigned',label:'Badal terisi',value:summary.assignedCount},{key:'waiting',label:'Badal menunggu',value:summary.waitingCount},{key:'other',label:'Status lainnya',value:summary.otherCount}]).map(item=><span key={item.key}><i className={`neo-bar-${item.key}`}/><T>{item.label}</T> <b>{number(item.value)}</b></span>)}</div>
        <div className="neo-panel-divider"/>
        <h4 className="neo-small-heading"><T>{'Badal menunggu hari ini'}</T></h4>
        {summary.waitingRows.length===0?<p className="neo-empty"><T>{'Tidak ada baris WAITING pada snapshot hari ini.'}</T></p>:<div className="neo-queue">{summary.waitingRows.slice(0,5).map(row=><div className="neo-queue-item" key={row.id}><span className="neo-period">JP {number(row.jam_ke)}</span><div><strong>{row.kelas} · {row.mapel}</strong><small>{row.guru_izin}</small></div></div>)}</div>}
        <button type="button" className="neo-text-button" onClick={()=>onNavigate('approved-leave-list')}><T>{'Daftar Badal dari Izin'}</T><ArrowRight size={16} aria-hidden="true"/></button>
      </section>
      <section className="neo-panel" aria-labelledby="neo-actions-heading"><div className="neo-panel-heading"><div><h3 id="neo-actions-heading"><T>{'Action Center'}</T></h3><p><T>{'Buka antrean resmi untuk status dan tindakan terbaru.'}</T></p></div><Bell size={20} aria-hidden="true"/></div>
        <div className="neo-workflow-list">
          <Workflow icon={ClipboardCheck} label="Persetujuan Izin" description="Jumlah pengajuan tersedia di antrean resmi" onClick={()=>onNavigate('approval-izin')}/>
          <Workflow icon={UserPlus} label="Badal menunggu hari ini" description="Proses penugasan dari izin disetujui" count={summary.waitingCount} onClick={()=>onNavigate('approved-leave-list')}/>
          <Workflow icon={FileWarning} label="Tugas belum lengkap" description="Hari ini dan tanggal mendatang" count={summary.missingTasks.length} onClick={()=>onNavigate('action-center')}/>
          <Workflow icon={AlertTriangle} label="Versi & Konflik Jadwal" description="Periksa konflik melalui workflow asli" onClick={()=>onNavigate('schedule-control-center')}/>
        </div>
        <button type="button" className="neo-text-button" onClick={()=>onNavigate('action-center')}><T>{'Buka Action Center'}</T><ArrowRight size={16} aria-hidden="true"/></button>
      </section>
    </div>
    {summary.missingTasks.length>0&&<section className="neo-panel" aria-labelledby="neo-task-heading"><div className="neo-panel-heading"><div><h3 id="neo-task-heading"><T>{'Antrean tugas guru'}</T></h3><p><T>{'Hari ini dan tanggal mendatang'}</T></p></div><strong className="neo-total">{number(summary.missingTasks.length)}</strong></div><div className="neo-queue">{summary.missingTasks.slice(0,4).map(task=><button type="button" className="neo-queue-item neo-queue-button" key={task.key} onClick={()=>{onSelectTeacher(task.absentTeacherName);onNavigate('lengkapi-tugas');}}><span className="neo-period">JP {number(task.period)}</span><div><strong>{task.absentTeacherName}</strong><small>{task.scheduleDate} · {task.classLabel} · {task.subjectLabel}</small></div><ArrowRight size={16} aria-hidden="true"/></button>)}</div></section>}
    <section className="neo-panel"><div className="neo-panel-heading"><h3><T>{'Akses cepat'}</T></h3></div><div className="neo-shortcut-grid"><Workflow icon={UserPlus} label="Input Badal" description="Penugasan guru pengganti" onClick={()=>onNavigate('input-pengganti')}/><Workflow icon={CalendarDays} label="Jadwal Kelas" description="Jadwal efektif per kelas" onClick={()=>onNavigate('jadwal-kelas')}/><Workflow icon={BarChart3} label="Management Analytics" description="Statistik operasional" onClick={()=>onNavigate('management-analytics')}/><Workflow icon={BookOpen} label="Kalender Pendidikan" description="Agenda sekolah" onClick={()=>onNavigate('education-calendar')}/></div></section>
  </section>;
}

export function TeacherDayOverview({rows,date,today,taskCount,onNavigate}:{rows:WorkspaceLesson[];date:string;today:string;taskCount:number;onNavigate:(page:ActivePage)=>void}) {
  const {t,language}=useLanguage();
  const [minutes,setMinutes]=useState(()=>schoolClockMinutes());
  useEffect(()=>{if(date!==today)return;const update=()=>{if(!document.hidden)setMinutes(schoolClockMinutes());};update();const timer=window.setInterval(update,30_000);document.addEventListener('visibilitychange',update);return()=>{window.clearInterval(timer);document.removeEventListener('visibilitychange',update);};},[date,today]);
  const summary=useMemo(()=>summarizeTeacherWorkspace(rows),[rows]);
  const preview=pickWorkspaceLesson(summary.active,date,today,minutes);
  const headings={empty:'Tidak ada agenda aktif',first:'Agenda terawal pada tanggal pilihan',current:'Berlangsung menurut jadwal',next:'JP berikutnya menurut jadwal',done:'Tidak ada JP berikutnya menurut jadwal'} as const;
  return <section className="neo-teacher-overview" aria-label={t('Ringkasan jadwal guru')}>
    <div className="neo-teacher-next"><div className="neo-teacher-next-label"><Clock size={17} aria-hidden="true"/><T>{headings[preview.kind]}</T><span>{date}</span></div>{preview.rows.length>0?<div className="neo-next-list">{preview.rows.map(row=><div key={row.id}><strong>JP {row.jam_ke} · {row.mapel || '—'}</strong><small>{row.kelas}{row.clock?` · ${row.clock}`:''}</small></div>)}</div>:<p><T>{'Periksa detail jadwal di bawah.'}</T></p>}<small className="neo-next-note"><T>{'Bukan konfirmasi kehadiran atau pelaksanaan kelas.'}</T></small></div>
    <div className="neo-metric-grid neo-teacher-metrics"><Metric icon={BookOpen} label="JP reguler" value={summary.regular} hint="JP aktif pada tanggal pilihan"/><Metric icon={UserPlus} label="JP Badal" value={summary.badal} hint="JP aktif pada tanggal pilihan" tone="success"/><Metric icon={AlertTriangle} label="JP perlu perhatian" value={summary.attention} hint="Izin, konflik atau pembatalan" tone="warning"/><Metric icon={FileWarning} label="Tugas belum lengkap" value={taskCount} hint="Hari ini dan tanggal mendatang" tone="danger" onClick={()=>onNavigate('lengkapi-tugas')}/></div>
    <div className="neo-teacher-shortcuts"><button type="button" onClick={()=>onNavigate('jadwal-lengkap')}><CalendarDays size={17} aria-hidden="true"/><T>{'Jadwal Pribadi'}</T></button><button type="button" onClick={()=>onNavigate('ajukan-izin')}><ClipboardCheck size={17} aria-hidden="true"/><T>{'Ajukan Izin'}</T></button><button type="button" onClick={()=>onNavigate('lengkapi-tugas')}><FileWarning size={17} aria-hidden="true"/><T>{'Lengkapi Tugas'}</T></button></div>
  </section>;
}
