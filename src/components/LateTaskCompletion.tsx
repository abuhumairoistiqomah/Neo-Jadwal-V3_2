import React, { useEffect, useMemo, useState } from "react";
import { ArrowLeft, CheckCircle2, Clock3, KeyRound, Link2, MessageCircle, Paperclip, Send, UploadCloud, UserRound } from "lucide-react";
import type { LogIzinItem, Teacher } from "../domain/models";
import { syncTaskResourcesWithText } from "../domain/taskResources";
import { isTaskRecoveryDateActive } from "../domain/date";
import { findStoredTaskAccess, groupPendingTasksByDay, nextPendingTaskOnSameDay, saveStoredTaskAccess, type StoredTaskAccess } from "../domain/taskRecovery";
import { uploadPublicLeaveTaskFile } from "../infrastructure/drive/publicLeaveTaskDriveBridge";
import { getCurrentUserContext } from "../infrastructure/auth/supabaseAuthRepository";
import { PublicLateTaskRepository } from "../infrastructure/repositories/publicLateTaskRepository";
import { buildLateTaskHandoffWhatsappMessage, findTeacherByName, whatsappDigits } from "../domain/whatsappTemplates";

import { T } from '../i18n/LanguageProvider';
interface LateTaskCompletionProps {
  teachers: Teacher[];
  logs: LogIzinItem[];
  selectedTeacher: string;
  setSelectedTeacher: (name: string) => void;
  driveBridgeUrl?: string;
  schoolToday: string;
  onTaskCompleted?: (args: { teacherName: string; scheduleDate: string; period: number; taskText: string }) => void;
  onBack: () => void;
}

interface MissingTaskSession {
  key: string;
  tanggal: string;
  jam_ke: number;
  guru_izin: string;
  guru_pengganti: string;
  /** Public, date-scoped contact from the active coverage (not the staff directory). */
  whatsapp_guru_pengganti: string | null;
  kelas: string;
  mapel: string;
}

function norm(value: unknown): string {
  return String(value ?? "").trim().toLocaleLowerCase("id-ID");
}

function formatDate(value: string): string {
  const match = value.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!match) return value;
  return `${match[3]}/${match[2]}/${match[1]}`;
}

function groupMissingTasks(logs: LogIzinItem[], teacherName: string, schoolToday: string): MissingTaskSession[] {
  const teacherKey = norm(teacherName);
  if (!teacherKey) return [];
  const buckets = new Map<string, LogIzinItem[]>();
  for (const log of logs) {
    if (norm(log.guru_izin) !== teacherKey) continue;
    if (!isTaskRecoveryDateActive(log.tanggal, schoolToday)) continue;
    if (!String(log.guru_pengganti || "").trim()) continue;
    if (String(log.tugas || "").trim()) continue;
    const key = [log.tanggal, Number(log.jam_ke), norm(log.guru_pengganti), norm(log.mapel)].join("|");
    const bucket = buckets.get(key) || [];
    bucket.push(log);
    buckets.set(key, bucket);
  }
  return [...buckets.entries()].map(([key, rows]) => ({
    key,
    tanggal: rows[0].tanggal,
    jam_ke: Number(rows[0].jam_ke),
    guru_izin: rows[0].guru_izin,
    guru_pengganti: rows[0].guru_pengganti,
    whatsapp_guru_pengganti: rows.find((row) => whatsappDigits(row.whatsapp_guru_pengganti))?.whatsapp_guru_pengganti || null,
    kelas: [...new Set(rows.map((row) => row.kelas).filter(Boolean))].join(" + "),
    mapel: [...new Set(rows.map((row) => row.mapel).filter(Boolean))].join(" + "),
  })).sort((a, b) => a.tanggal.localeCompare(b.tanggal) || a.jam_ke - b.jam_ke);
}

export const LateTaskCompletion: React.FC<LateTaskCompletionProps> = ({
  teachers,
  logs,
  selectedTeacher,
  setSelectedTeacher,
  driveBridgeUrl = "",
  schoolToday,
  onTaskCompleted,
  onBack,
}) => {
  const repository = useMemo(() => new PublicLateTaskRepository(), []);
  const missingSessions = useMemo(() => groupMissingTasks(logs, selectedTeacher, schoolToday), [logs, selectedTeacher, schoolToday]);
  const [activeKey, setActiveKey] = useState("");
  const [description, setDescription] = useState("");
  const [files, setFiles] = useState<File[]>([]);
  const [taskPassword, setTaskPassword] = useState("");
  const [isAdminAuthenticated, setIsAdminAuthenticated] = useState(false);
  const [access, setAccess] = useState<StoredTaskAccess | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");
  const [completedKeys, setCompletedKeys] = useState<Set<string>>(new Set());

  const active = missingSessions.find((item) => item.key === activeKey) || null;
  const visibleSessions = missingSessions.filter((item) => !completedKeys.has(item.key));
  // Preserve the full session shape (class, subject and substitute contact) after grouping.
  const dailyGroups = groupPendingTasksByDay<MissingTaskSession>(visibleSessions);
  const activeDay = dailyGroups.find((group) => group.date === active?.tanggal) || null;
  useEffect(() => {
    let disposed=false;
    void getCurrentUserContext().then(user=>{
      if(!disposed){
        const staff=Boolean(user?.roles.some(role=>role==='ADMIN'||role==='WAKASEK'));
        setIsAdminAuthenticated(staff);
        if(staff)setAccess(null); // Do not reuse a stale guest upload token after admin login.
      }
    }).catch(()=>{if(!disposed) setIsAdminAuthenticated(false);});
    return ()=>{disposed=true;};
  },[]);
  // Authenticated ADMIN/WAKASEK unlocks the selected session through a role-checked RPC.
  // The visible Admin Mode toggle is deliberately not considered authentication.
  useEffect(()=>{
    if(!isAdminAuthenticated||!active||access)return;
    let disposed=false;
    setBusy(true);setError('');
    void repository.unlockByTaskPassword({
      teacherName:active.guru_izin,scheduleDate:active.tanggal,period:active.jam_ke,
    }).then(recovered=>{
      if(disposed)return;
      const next:StoredTaskAccess={...recovered};
      saveStoredTaskAccess(next);setAccess(next);
    }).catch(err=>{if(!disposed)setError(err instanceof Error?err.message:String(err));})
      .finally(()=>{if(!disposed)setBusy(false);});
    return ()=>{disposed=true;};
  },[isAdminAuthenticated,active?.key,access,repository]);

  const openSubstituteWhatsapp = (session: MissingTaskSession) => {
    const substitute = findTeacherByName(teachers, session.guru_pengganti);
    // Guest teacher rows intentionally have no phone number. Use the scoped
    // contact on this exact coverage session; admin directory is only fallback.
    const phone = whatsappDigits(session.whatsapp_guru_pengganti || substitute?.whatsapp_e164);
    if (!phone) {
      window.alert(`Kontak WhatsApp ${session.guru_pengganti} tidak tersedia untuk penugasan pada tanggal ini.`);
      return;
    }
    const message = buildLateTaskHandoffWhatsappMessage({
      substituteName: session.guru_pengganti,
      substituteTeacher: substitute,
      absentTeacherName: session.guru_izin,
      dateLabel: formatDate(session.tanggal),
      period: session.jam_ke,
      subject: session.mapel,
      className: session.kelas,
    });
    window.open(`https://wa.me/${phone}?text=${encodeURIComponent(message)}`, "_blank", "noopener,noreferrer");
  };

  const selectSession = (session: MissingTaskSession) => {
    setActiveKey(session.key);
    setDescription("");
    setFiles([]);
    setError("");
    setMessage("");
    const stored = findStoredTaskAccess(session.guru_izin, session.tanggal);
    // Switching JP on the same date must never discard an already-unlocked day.
    setAccess((current) => {
      if (isAdminAuthenticated) return null;
      if (current && current.scheduleDate === session.tanggal
        && norm(current.teacherName) === norm(session.guru_izin)
        && (!current.expiresAt || new Date(current.expiresAt).getTime() > Date.now())) return current;
      return stored;
    });
    setTaskPassword("");
  };

  const recoverAccess = async () => {
    if(!active)return;
    if(!taskPassword.trim()){setError('Masukkan Password Tugas dari admin.');return;}
    setBusy(true);setError('');
    try{
      const recovered=await repository.unlockByTaskPassword({
        teacherName:active.guru_izin,scheduleDate:active.tanggal,
        period:active.jam_ke,password:taskPassword,
      });
      const next:StoredTaskAccess={...recovered};
      saveStoredTaskAccess(next);setAccess(next);
      setTaskPassword('');setMessage(`Akses tanggal ${formatDate(active.tanggal)} terbuka untuk semua JP dalam pengajuan ini. Silakan isi tugas satu per satu.`);
    }catch(err){setError(err instanceof Error?err.message:String(err));}
    finally{setBusy(false);}
  };

  const submitTask = async () => {
    if (!active || !access) return;
    const resources = syncTaskResourcesWithText(description, []).filter((item) => item.resource_type === "LINK");
    if (!description.trim() && resources.length === 0 && files.length === 0) {
      setError("Isi teks/link tugas atau pilih minimal satu file.");
      return;
    }
    setBusy(true);
    setError("");
    setMessage("");
    try {
      await repository.completeTask({
        requestCode: access.requestCode,
        uploadToken: access.uploadToken,
        period: active.jam_ke,
        description,
        resources,
      });
      const uploadedUrls: string[] = [];
      for (const file of files) {
        const uploaded = await uploadPublicLeaveTaskFile({
          apiUrl: driveBridgeUrl,
          requestCode: access.requestCode,
          uploadToken: access.uploadToken,
          period: active.jam_ke,
          scheduleDate: active.tanggal,
          file,
        });
        if (uploaded.url) uploadedUrls.push(uploaded.url);
      }
      const taskText = [
        description.trim(),
        ...resources.map((resource) => resource.url),
        ...uploadedUrls,
      ].filter(Boolean).filter((value, index, values) => values.indexOf(value) === index).join("\n");
      onTaskCompleted?.({
        teacherName: active.guru_izin,
        scheduleDate: active.tanggal,
        period: active.jam_ke,
        taskText: taskText || "Tugas/material telah dikirim guru pengampu.",
      });
      const nextSession = nextPendingTaskOnSameDay(visibleSessions, active);
      setCompletedKeys((current) => new Set([...current, active.key]));
      setMessage(nextSession
        ? `Tugas JP ${active.jam_ke} tersimpan. Lanjut otomatis ke JP ${nextSession.jam_ke} tanpa memasukkan password lagi.`
        : `Semua tugas yang tertunda pada ${formatDate(active.tanggal)} sudah dikirim. Tidak perlu memasukkan password lagi untuk JP yang selesai.`);
      setDescription("");
      setFiles([]);
      // Keep the date-scoped access token; it can be used for the remaining JP.
      setActiveKey(nextSession?.key || "");
    } catch (err) {
      const cause=err instanceof Error?err.message:String(err);
      if(cause.includes('PUBLIC_TASK_UPLOAD_NOT_AUTHORIZED')){
        setAccess(null);
        setError('Token upload telah kedaluwarsa atau direset. Buka akses lagi dengan Password Tugas.');
      }else setError(cause);
    } finally {
      setBusy(false);
    }
  };

  const sortedTeachers = [...teachers].filter((t) => t.nama).sort((a, b) => a.nama.localeCompare(b.nama, "id-ID", { sensitivity: "base" }));

  return (
    <div className="neo-operations neo-task-completion space-y-6">
      <div className="neo-op-heading flex items-start gap-3">
        <button type="button" onClick={onBack} className="mt-1 p-2 rounded-xl border border-slate-200 bg-white hover:bg-slate-50 text-slate-600">
          <ArrowLeft className="w-5 h-5" />
        </button>
        <div>
          <div className="text-xs font-extrabold uppercase tracking-[0.14em] text-violet-700"><T>{"Lengkapi Tugas Badal"}</T></div>
          <h2 className="text-2xl sm:text-3xl font-black text-slate-900 mt-1">Lengkapi Tugas Badal</h2>
          <p className="text-sm text-slate-500 mt-1 max-w-2xl">Satu kali masukkan Password Tugas untuk membuka semua JP yang perlu dilengkapi pada tanggal izin yang sama. Isi materi setiap JP secara terpisah; setelah dikirim, sistem melanjutkan ke JP berikutnya.</p>
        </div>
      </div>

      {error && <div className="rounded-2xl border border-red-200 bg-red-50 px-4 py-3 text-sm font-semibold text-red-700">{error}</div>}
      {message && <div className="rounded-2xl border border-emerald-200 bg-emerald-50 px-4 py-3 text-sm font-semibold text-emerald-800">{message}</div>}

      <section className="neo-op-surface rounded-3xl border border-slate-200 bg-white p-3 sm:p-5 shadow-sm">
        <label className="text-xs font-black uppercase tracking-wide text-slate-500"><T>{"Nama Guru"}</T></label>
        <div className="relative mt-2">
          <UserRound className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-slate-400" />
          <select value={selectedTeacher} onChange={(e) => { setSelectedTeacher(e.target.value); setActiveKey(""); setAccess(null); setTaskPassword(""); setCompletedKeys(new Set()); }} className="w-full rounded-xl border border-slate-200 bg-slate-50 pl-10 pr-4 py-3 text-sm font-semibold">
            <option value="">Pilih guru...</option>
            {sortedTeachers.map((teacher) => <option key={teacher.id || teacher.nama} value={teacher.nama}>{teacher.nama}</option>)}
          </select>
        </div>
      </section>

      {!selectedTeacher ? (
        <div className="rounded-3xl border border-dashed border-slate-300 bg-white p-10 text-center text-slate-500">Pilih nama guru untuk mengecek tugas badal yang masih kosong.</div>
      ) : visibleSessions.length === 0 ? (
        <div className="rounded-3xl border border-emerald-200 bg-emerald-50 p-10 text-center">
          <CheckCircle2 className="w-9 h-9 text-emerald-600 mx-auto" />
          <div className="font-black text-emerald-900 mt-2">Tidak ada tugas badal yang tertinggal</div>
          <div className="text-sm text-emerald-700 mt-1">Semua badal aktif untuk guru ini sudah memiliki tugas/material.</div>
        </div>
      ) : (
        <div className="neo-op-task-grid grid lg:grid-cols-[0.9fr_1.1fr] gap-5 items-start">
          <section className="rounded-3xl border border-amber-200 bg-amber-50/50 p-4 space-y-3">
            <div className="font-black text-amber-950 flex items-center gap-2"><Clock3 className="w-5 h-5" /> {visibleSessions.length} JP belum lengkap • {dailyGroups.length} tanggal</div>
            {dailyGroups.map((day) => (
              <div key={day.date} className="rounded-2xl border border-amber-200 bg-white p-3 space-y-2">
                <button type="button" onClick={() => selectSession(day.sessions[0])}
                  className="w-full flex items-center justify-between gap-2 text-left">
                  <span className="font-black text-sm text-slate-900">{formatDate(day.date)}</span>
                  <span className="rounded-lg bg-violet-100 text-violet-900 px-2 py-1 text-[11px] font-bold">{day.sessions.length} JP • 1× buka akses</span>
                </button>
                {day.sessions.map((session) => (
                  <div key={session.key} className={`rounded-xl border p-3 transition-colors ${activeKey === session.key ? "border-violet-400 bg-violet-50" : "border-slate-200 bg-slate-50 hover:border-violet-200"}`}>
                    <button type="button" onClick={() => selectSession(session)} className="w-full text-left">
                      <div className="flex items-center justify-between gap-2"><span className="font-black text-sm">JP {session.jam_ke} • {session.mapel}</span><span className="text-[10px] font-black text-amber-800">BELUM ADA TUGAS</span></div>
                      <div className="text-xs text-slate-500 mt-1">{session.kelas}</div>
                      <div className="text-xs text-slate-600 mt-1">Badal: <strong>{session.guru_pengganti}</strong></div>
                    </button>
                    <button type="button" onClick={() => openSubstituteWhatsapp(session)}
                      className="mt-2 w-full rounded-lg border border-emerald-200 bg-emerald-50 hover:bg-emerald-100 px-3 py-2 text-xs font-black text-emerald-700 flex items-center justify-center gap-2"
                      title={`Hubungi ${session.guru_pengganti} melalui WhatsApp`}>
                      <MessageCircle className="w-4 h-4" /> Hubungi Guru Badal
                    </button>
                  </div>
                ))}
              </div>
            ))}
          </section>

          <section className="rounded-3xl border border-slate-200 bg-white p-5 shadow-sm">
            {!active ? (
              <div className="py-12 text-center text-sm text-slate-400">Pilih salah satu JP di sebelah kiri.</div>
            ) : (
              <div className="space-y-5">
                <div>
                  <div className="font-black text-lg text-slate-900"><T>{"JP"}</T> {active.jam_ke} • {active.mapel}</div>
                  <div className="text-sm text-slate-500">{active.kelas} • {formatDate(active.tanggal)}</div>
                  <div className="mt-2 rounded-lg bg-emerald-50 border border-emerald-200 px-3 py-2 text-xs font-semibold text-emerald-800">
                    Akses harian: {access ? 'Terbuka untuk JP lain pada tanggal ini' : `Buka sekali untuk ${activeDay?.sessions.length || 1} JP tanggal ini`}. Tugas setiap JP tetap disimpan secara terpisah.
                  </div>
                </div>

                {!access ? (
                  <div className="rounded-2xl border border-violet-200 bg-violet-50 p-4 space-y-3">
                    <div className="font-black text-violet-900 flex items-center gap-2"><KeyRound className="w-4 h-4" /> {isAdminAuthenticated ? 'Membuka akses admin' : 'Password Tugas'}</div>
                    {isAdminAuthenticated ? (
                      <p className="text-xs text-violet-700">Admin yang sudah login membuka akses otomatis. Tidak perlu memasukkan password.</p>
                    ) : (
                      <>
                        <p className="text-xs text-violet-700">Masukkan sekali untuk semua JP pada {formatDate(active.tanggal)} yang termasuk pengajuan izin ini. Tidak perlu ulangi password setiap pindah JP.</p>
                        <input type="password" autoComplete="off" value={taskPassword} onChange={e=>setTaskPassword(e.target.value.toUpperCase().replace(/[^A-Z]/g,'').slice(0,24))} placeholder="Password Tugas" aria-label="Password Tugas" className="w-full rounded-xl border border-violet-200 bg-white px-3 py-2.5 text-sm font-mono" />
                        <button disabled={busy} onClick={() => void recoverAccess()} className="w-full rounded-xl bg-violet-600 hover:bg-violet-700 text-white font-black text-sm py-2.5 disabled:opacity-50">{busy ? "Memeriksa..." : "Buka Akses Tugas"}</button>
                      </>
                    )}
                  </div>
                ) : (
                  <>
                    <div>
                      <label className="text-xs font-black uppercase tracking-wide text-slate-500">Teks / Link Tugas</label>
                      <textarea value={description} onChange={(e) => setDescription(e.target.value)} rows={5} placeholder="Contoh: Kerjakan halaman 35–37 atau paste link Google Classroom/Drive." className="mt-2 w-full resize-y rounded-xl border border-slate-200 bg-slate-50 px-4 py-3 text-sm" />
                      {syncTaskResourcesWithText(description, []).some((item) => item.resource_type === "LINK") && <div className="mt-2 text-xs font-bold text-blue-700 flex items-center gap-1"><Link2 className="w-3.5 h-3.5" /> Link terdeteksi otomatis</div>}
                    </div>
                    <div>
                      <label className="inline-flex items-center gap-2 rounded-xl border border-violet-200 bg-violet-50 hover:bg-violet-100 text-violet-700 px-3 py-2.5 text-xs font-black cursor-pointer">
                        <UploadCloud className="w-4 h-4" /> <T>{"Pilih File Tugas"}</T>
                        <input type="file" multiple className="hidden" onChange={(e) => { const picked = Array.from(e.target.files || []); setFiles((current) => [...current, ...picked]); e.currentTarget.value = ""; }} />
                      </label>
                      <div className="mt-2 flex flex-wrap gap-2">
                        {files.map((file, index) => <span key={`${file.name}-${index}`} className="inline-flex items-center gap-1 rounded-lg border border-emerald-200 bg-emerald-50 px-2 py-1 text-[11px] font-bold text-emerald-800"><Paperclip className="w-3 h-3" /> {file.name}<button type="button" onClick={() => setFiles((current) => current.filter((_, i) => i !== index))} className="ml-1 text-red-600">×</button></span>)}
                      </div>
                    </div>
                    <button disabled={busy} onClick={() => void submitTask()} className="w-full rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white font-black py-3 flex items-center justify-center gap-2 disabled:opacity-50"><Send className="w-4 h-4" /> {busy ? "Menyimpan..." : "Kirim Tugas ke Badal"}</button>
                  </>
                )}
              </div>
            )}
          </section>
        </div>
      )}
    </div>
  );
};
