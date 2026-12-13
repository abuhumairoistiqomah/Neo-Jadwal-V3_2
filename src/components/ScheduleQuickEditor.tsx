import React, { useEffect, useMemo, useState } from "react";
import { AlertTriangle, CheckCircle2, Loader2, Pencil, Plus, Save, Trash2, X } from "lucide-react";
import type { JadwalInsidentalItem, KalenderAkademikItem, LogIzinItem, ScheduleItem } from "../domain/models";
import { buildDatedEditorAvailability } from "../domain/schedule/editorDatedAvailability";
import { SearchableSelect } from "./ui/SearchableSelect";
import { normalizeImportKey } from "../domain/scheduleImport";
import { rankScheduleEditorTeachers, scheduleEditorCandidateLabel } from "../domain/scheduleEditorCandidate";
import { ScheduleAdminRepository, type ScheduleAdminContext } from "../infrastructure/repositories/scheduleAdminRepository";
import { getCurrentUserContext } from "../infrastructure/auth/supabaseAuthRepository";
import { dateMatchesScheduleDay, nextOccurrenceISO, type ScheduleMutationMode } from "../domain/scheduleMutation";
import { parseScheduleClassMode, type ScheduleClassMode } from "../domain/schedule/classMode";
import { matchingSharedMasterIds } from "../domain/schedule/quickEditSharedSession";
import { timeForInput, validateDatedTimeOverride } from "../domain/schedule/datedTimeOverride";

import { buildEffectiveScheduleForDate, visibleIncidentalReason } from "../domain/schedule/effectiveSchedule";
import { teacherNames, slotKey, sessionRows, findSwapTargets, replaceTeacher, overlaps } from "../domain/schedule/datedTeacherSwap";
import { classAvailableOn } from "../domain/schedule/temporaryClasses";
import { findMergeTargets, mergeDatedDraft } from "../domain/schedule/datedClassMerge";
import { effectiveDraftDay, draftConflicts } from "../domain/schedule/weeklyMultiEdit";
import { SupabaseScheduleRepository } from "../infrastructure/repositories/supabaseScheduleRepository";
import { SupabaseScheduleVersionRepository } from "../infrastructure/repositories/supabaseScheduleVersionRepository";
import { T } from '../i18n/LanguageProvider';
const DAY_OPTIONS = [
  { name: "Senin", value: 1 },
  { name: "Selasa", value: 2 },
  { name: "Rabu", value: 3 },
  { name: "Kamis", value: 4 },
  { name: "Jumat", value: 5 },
  { name: "Sabtu", value: 6 },
];

interface ScheduleQuickEditorProps {
  items: ScheduleItem[];
  allSchedules: ScheduleItem[];
  incidentals?: JadwalInsidentalItem[];
  logs?: LogIzinItem[];
  kalenderAkademik?: KalenderAkademikItem[];
  initialDate?: string;
  datedOnly?: boolean;
  onClose: () => void;
  onSaved: () => Promise<void> | void;
}

function dayNumber(day: string): number {
  return DAY_OPTIONS.find((entry) => normalizeImportKey(entry.name) === normalizeImportKey(day))?.value || 1;
}

function inferRotationWeeks(note: string): number {
  const match = String(note || "").match(/(?:1\s*kali\s*\/\s*)?(2|3|4)\s*minggu/i);
  return match ? Number(match[1]) : 4;
}

export const ScheduleQuickEditor: React.FC<ScheduleQuickEditorProps> = ({ items, allSchedules, incidentals = [], logs = [], kalenderAkademik = [], initialDate, datedOnly = false, onClose, onSaved }) => {
  const primary = items[0];
  // Opening a dated effective slot must not leak its temporary clock into
  // the default permanent-edit fields.
  const canonicalMaster = allSchedules.find((row) =>
    row.id === (primary as (ScheduleItem & { masterId?: string }) | undefined)?.masterId
    || row.id === primary?.id);
  const masterStart = canonicalMaster?.mulai || primary?.mulai || "";
  const masterEnd = canonicalMaster?.selesai || primary?.selesai || "";
  const repo = useMemo(() => new ScheduleAdminRepository(), []);
  const [context, setContext] = useState<ScheduleAdminContext | null>(null);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [subject, setSubject] = useState(primary?.mapel || "");
  const [classId, setClassId] = useState<string>("");
  const [day, setDay] = useState(dayNumber(primary?.hari || "Senin"));
  const [period, setPeriod] = useState(Number(primary?.jam_ke || 1));
  const [startTime, setStartTime] = useState(masterStart);
  const [endTime, setEndTime] = useState(masterEnd);
  const [useDatedTime, setUseDatedTime] = useState(false);
  const [roomId, setRoomId] = useState(primary?.ruangan || "");
  const initialClassMode = parseScheduleClassMode(primary?.kelasgabung);
  const [combined, setCombined] = useState(initialClassMode === "ALTERNATING" ? false : items.length > 1 || initialClassMode === "COMBINED");
  const [alternating, setAlternating] = useState(initialClassMode === "ALTERNATING");
  const [specialNote, setSpecialNote] = useState(primary?.keterangan_khusus || "");
  const [rotationEveryWeeks, setRotationEveryWeeks] = useState(() => inferRotationWeeks(primary?.keterangan_khusus || ""));
  const [teacherIds, setTeacherIds] = useState<string[]>([]);
  const [mutationMode, setMutationMode] = useState<ScheduleMutationMode>((datedOnly || initialDate) ? "INCIDENTAL" : "PERMANENT");
  const [incidentalDate, setIncidentalDate] = useState(() => {
    const candidate = String(initialDate || "").trim();
    return candidate && dateMatchesScheduleDay(candidate, primary?.hari || "")
      ? candidate
      : nextOccurrenceISO(primary?.hari || "Senin");
  });
  const [incidentalReason, setIncidentalReason] = useState("");
  const [swapChoice, setSwapChoice] = useState(-1);
  const [mergeChoice, setMergeChoice] = useState(-1);
  const [incidentalType, setIncidentalType] = useState("Perubahan Jadwal");

  useEffect(() => {
    void getCurrentUserContext().then(async (auth) => {
      if (!auth?.roles.includes("ADMIN")) throw new Error("Quick Edit Jadwal hanya dapat dijalankan oleh role ADMIN.");
      return repo.loadContext();
    }).then((ctx) => {
      setContext(ctx);
      const currentClass = ctx.classes.find((row) => normalizeImportKey(row.display_name) === normalizeImportKey(primary?.kelas) || normalizeImportKey(row.code) === normalizeImportKey(primary?.kelas));
      setClassId(currentClass?.id || "");
      const currentNames = [primary?.guru1, primary?.guru2, primary?.guru3, primary?.guru4, primary?.guru5, primary?.guru6].filter(Boolean).map(String);
      const ids = currentNames.map((name) => ctx.teachers.find((teacher) => [teacher.full_name, teacher.short_name, teacher.legacy_name].some((candidate) => normalizeImportKey(candidate) === normalizeImportKey(name)))?.id).filter(Boolean) as string[];
      setTeacherIds(ids);
    }).catch((err) => setError(err instanceof Error ? err.message : "Gagal memuat editor jadwal.")).finally(() => setLoading(false));
  }, []);

  useEffect(() => {
    if (mutationMode !== "INCIDENTAL") return;
    const existing = incidentals.find((row) => row.tanggal === incidentalDate
      && Number(row.jam_ke) === Number(primary?.jam_ke)
      && normalizeImportKey(row.kelas) === normalizeImportKey(primary?.kelas));
    setUseDatedTime(Boolean(existing?.mulai && existing?.selesai));
    setStartTime(timeForInput(existing?.mulai || (datedOnly ? primary?.mulai : masterStart)));
    setEndTime(timeForInput(existing?.selesai || (datedOnly ? primary?.selesai : masterEnd)));
  }, [mutationMode, incidentalDate, incidentals, primary?.kelas, primary?.jam_ke, masterStart, masterEnd]);

  // A dated edit starts with the latest effective values for that class/JP.
  // Switching back to permanent must restore the canonical master, never
  // accidentally persist an incidental teacher/subject into the master.
  useEffect(() => {
    if (!context || !primary) return;
    const source = mutationMode === "INCIDENTAL"
      ? scheduledRows.find((row) =>
          normalizeImportKey(row.kelas) === normalizeImportKey(primary.kelas)
          && Number(row.jam_ke) === Number(primary.jam_ke))
      : canonicalMaster;
    const current = source || (datedOnly ? primary : canonicalMaster || primary);
    if (mutationMode === "INCIDENTAL") {
      const existing = incidentals.find(r => r.tanggal === incidentalDate && Number(r.jam_ke) === Number(primary.jam_ke) && normalizeImportKey(r.kelas) === normalizeImportKey(primary.kelas));
      setIncidentalReason(visibleIncidentalReason(existing?.alasan)); setIncidentalType(existing?.tipe_insidental || "Perubahan Jadwal");
    }
    setSubject(current.mapel || "");
    setRoomId(current.ruangan || "");
    setSpecialNote(current.keterangan_khusus || "");
    const currentMode = parseScheduleClassMode(current.kelasgabung);
    setAlternating(currentMode === "ALTERNATING");
    setCombined(currentMode === "COMBINED" || ((mutationMode === "INCIDENTAL" ? datedGroup.length : items.length) > 1 && currentMode !== "ALTERNATING"));
    const names = [current.guru1, current.guru2, current.guru3, current.guru4, current.guru5, current.guru6]
      .filter(Boolean).map(String);
    setTeacherIds(names.map((name) => context.teachers.find((teacher) =>
      [teacher.full_name, teacher.short_name, teacher.legacy_name].some((candidate) =>
        normalizeImportKey(candidate) === normalizeImportKey(name)))?.id).filter(Boolean) as string[]);
  // Intentional: only reinitialize when changing date or edit mode, not when
  // each field is typed or when external data re-renders this modal.
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [context, mutationMode, incidentalDate]);

  const selectedTeachers = useMemo(() => {
    if (!context) return [];
    return teacherIds.map((id) => context.teachers.find((teacher) => teacher.id === id)).filter(Boolean) as ScheduleAdminContext["teachers"];
  }, [context, teacherIds]);

  const targetClassNames = useMemo(() => {
    if (!context) return items.map((item) => item.kelas);
    const selectedClassName = items.length === 1 && classId
      ? context.classes.find((row) => row.id === classId)?.display_name || items[0]?.kelas
      : null;
    return selectedClassName ? [selectedClassName] : items.map((item) => item.kelas);
  }, [context, items, classId]);

  const datedAvailability = useMemo(() => buildDatedEditorAvailability({
    date: incidentalDate, schedules: allSchedules, incidentals, logs, kalenderAkademik,
  }), [incidentalDate, allSchedules, incidentals, logs, kalenderAkademik]);

  const scheduledRows = useMemo(() => buildEffectiveScheduleForDate({date:incidentalDate, schedules:allSchedules, jadwalInsidental:incidentals, logs, kalenderAkademik}).filter(r=>r.isActive), [incidentalDate,allSchedules,incidentals,logs,kalenderAkademik]);
  const datedSeed = scheduledRows.find(r=>slotKey(r)===slotKey(primary));
  const datedGroup = datedSeed ? sessionRows(datedSeed,scheduledRows) : items;
  const editRows = mutationMode === "INCIDENTAL" ? datedGroup : items;
  const resolveIds = (names:string[]) => names.map(name=> {
    const matches = context?.teachers.filter(t=>[t.full_name,t.short_name,t.legacy_name].some(n=>normalizeImportKey(n)===normalizeImportKey(name))) || [];
    if(matches.length!==1) throw Error(`Identitas guru belum unik: ${name}`); return matches[0].id;
  });
  let originalIds:string[] = [];
  try { if(context&&datedSeed) originalIds=resolveIds(teacherNames(datedSeed)); } catch { /* ordinary edit retains existing validation */ }
  const removed=originalIds.filter(id=>!teacherIds.includes(id));
  const added=teacherIds.filter(id=>!originalIds.includes(id));
  const incoming=context?.teachers.find(t=>t.id===added[0]);
  const swapGroupsByTeacher = useMemo(()=>new Map((context?.teachers||[]).map(t=>[t.id, [...new Map([t.full_name,t.short_name,t.legacy_name].filter(Boolean).flatMap(n=>findSwapTargets(datedGroup,scheduledRows,String(n))).map(g=>[g.map(slotKey).join(";"),g])).values()]])),[context,datedSeed,scheduledRows]);
  const swapTargets=mutationMode==="INCIDENTAL"&&datedSeed&&removed.length===1&&added.length===1&&incoming
    ? (swapGroupsByTeacher.get(incoming.id)||[]) : [];
  const swapTarget=swapTargets.length===1 ? swapTargets[0] : swapTargets[swapChoice];
  const hasSwap=swapTargets.length>0;
  const mergeNames = (context?.teachers || []).filter(t=>added.includes(t.id)).flatMap(t=>[t.full_name,t.short_name,t.legacy_name].filter(Boolean).map(String));
  const mergeTargets = mutationMode === "INCIDENTAL" && datedSeed ? findMergeTargets(datedGroup,scheduledRows,mergeNames) : [];
  const mergeTarget = mergeTargets.length===1 ? mergeTargets[0] : mergeTargets[mergeChoice];
  useEffect(()=>{setSwapChoice(-1);setMergeChoice(-1);},[incidentalDate,mutationMode]);
  const sharedMasterIds = useMemo(() => mutationMode === "PERMANENT" && context
    ? matchingSharedMasterIds(allSchedules, context.teachers, {
        dayName: DAY_OPTIONS.find(option => option.value === day)?.name || "Senin", period,
        classNames: targetClassNames, subject, roomId, startTime, endTime, teacherIds,
        combined: combined && !alternating,
      }) : new Set<string>(),
    [mutationMode, context, allSchedules, day, period, targetClassNames, subject, roomId, startTime, endTime, teacherIds, combined, alternating]);

  const teacherCandidates = useMemo(() => {
    if (!context) return [];
    const dayName = DAY_OPTIONS.find((option) => option.value === day)?.name || "Senin";
    return rankScheduleEditorTeachers({
      teachers: context.teachers,
      classNames: targetClassNames,
      schedules: mutationMode === "INCIDENTAL" ? datedAvailability : allSchedules,
      editingScheduleIds: [...editRows.map((item) => item.id), ...sharedMasterIds],
      dayName,
      period,
      targetClassMode: mutationMode === "PERMANENT"
        ? (alternating ? "ALTERNATING" : combined ? "COMBINED" : "NORMAL")
        : undefined,
    });
  }, [context, targetClassNames, allSchedules, datedAvailability, items, day, period, alternating, combined, mutationMode, sharedMasterIds]);

  const teacherWarnings = useMemo(() => {
    const selected = new Set(teacherIds);
    return teacherCandidates
      .filter((candidate) => selected.has(candidate.teacher.id) && candidate.hasConflict)
      .flatMap((candidate) => candidate.conflictLabels.map((label) => `Guru ${candidate.teacher.full_name} berpotensi bentrok dengan ${label}.`));
  }, [teacherCandidates, teacherIds]);

  const hardConflicts = useMemo(() => {
    const out: string[] = [];
    if (!context) return out;
    const editingIds = new Set(editRows.map((item) => item.id));
    const classNames = new Set(targetClassNames.map((name) => normalizeImportKey(name)));
    (mutationMode === "INCIDENTAL" ? datedAvailability : allSchedules).forEach((schedule) => {
      if (editingIds.has(schedule.id)) return;
      if (dayNumber(schedule.hari) !== day || Number(schedule.jam_ke) !== period) return;
      if ((mutationMode === "PERMANENT" && alternating) || parseScheduleClassMode(schedule.kelasgabung) === "ALTERNATING") return;
      if (classNames.has(normalizeImportKey(schedule.kelas))) out.push(`Kelas ${schedule.kelas} sudah punya jadwal pada slot ini.`);
      if (roomId && normalizeImportKey(schedule.ruangan) === normalizeImportKey(roomId) && !sharedMasterIds.has(schedule.id)) out.push(`Ruangan ${roomId} sudah dipakai ${schedule.kelas} pada slot ini.`);
    });
    return [...new Set(out)];
  }, [context, items, allSchedules, datedAvailability, day, period, roomId, targetClassNames, alternating, mutationMode, sharedMasterIds]);

  const classMode: ScheduleClassMode = alternating ? "ALTERNATING" : combined ? "COMBINED" : "NORMAL";
  const persistedSpecialNote = alternating && !specialNote.trim() ? `1 kali / ${rotationEveryWeeks} minggu` : specialNote;

  const saveSwap = async () => {
    if(!context||!swapTarget||!datedSeed||busy) return;
    setError(null);
    try {
      const changes = [...datedGroup.map(row=>({row,from:removed[0],to:added[0]})), ...swapTarget.map(row=>({row,from:added[0],to:removed[0]}))].map(({row,from,to})=>{
        const cls=context.classes.find(c=>[c.code,c.display_name].some(n=>normalizeImportKey(n)===normalizeImportKey(row.kelas)));
        if(!cls) throw Error(`Kelas tidak ditemukan: ${row.kelas}`);
        const existing=incidentals.find(r=>r.tanggal===incidentalDate&&slotKey({...row,kelas:r.kelas,jam_ke:r.jam_ke})===slotKey(row));
        const expected=resolveIds(teacherNames(row));
        replaceTeacher(expected,from,to); // validate both teams before RPC
        return {class_id:cls.id,period:Number(row.jam_ke),incidental_id:existing?.id||null,master_id:scheduledRows.find(r=>slotKey(r)===slotKey(row))?.masterId||null,expected_teacher_ids:expected,from_teacher_id:from,to_teacher_id:to};
      });
      const otherEdits=subject.trim()!==datedSeed.mapel.trim()||roomId!==(datedSeed.ruangan||"")||specialNote!==(datedSeed.keterangan_khusus||"")||classMode!==parseScheduleClassMode(datedSeed.kelasgabung)||timeForInput(startTime)!==timeForInput(datedSeed.mulai)||timeForInput(endTime)!==timeForInput(datedSeed.selesai);
      if(otherEdits&&!window.confirm("Swap hanya menukar guru. Perubahan mapel, ruang, jam atau catatan pada draf ini tidak ikut disimpan. Lanjutkan swap?"))return;
      const changedSlots=new Set([...datedGroup,...swapTarget].map(slotKey));
      const remainingConflicts = datedAvailability.filter(r=>!changedSlots.has(slotKey(r)) && (datedGroup.some(a=>overlaps(a,r))&&teacherNames(r).some(n=>normalizeImportKey(n)===normalizeImportKey(incoming?.full_name)) || swapTarget.some(a=>overlaps(a,r))&&teacherNames(r).some(n=>normalizeImportKey(n)===normalizeImportKey(context.teachers.find(t=>t.id===removed[0])?.full_name))));
      const warnings=logs.filter(l=>l.tanggal===incidentalDate && [removed[0],added[0]].some(id=>{const name=context.teachers.find(t=>t.id===id)?.full_name;return name&&[l.guru_izin,l.guru_pengganti].some(n=>normalizeImportKey(n)===normalizeImportKey(name));}));
      if(!window.confirm(`Tukar guru pada ${datedGroup.map(r=>r.kelas).join(' + ')} ↔ ${swapTarget.map(r=>r.kelas).join(' + ')}?${warnings.length?'\nAda izin/Badal terkait pada tanggal ini; histori tidak diubah.':''}${remainingConflicts.length?'\nBentrok tersisa: '+remainingConflicts.map(r=>r.kelas+' JP '+r.jam_ke).join(', '):''}\nMapel, waktu, kelas, ruangan tetap. Master tidak berubah.`))return;
      setBusy(true); await repo.swapDatedTeachers(incidentalDate,changes); await onSaved(); onClose();
    } catch(err){setError(err instanceof Error?err.message:String(err));} finally {setBusy(false);}
  };
  const saveMerge = async () => {
    if (!context || !mergeTarget || !datedSeed || busy) return;
    setError(null); setBusy(true);
    try {
      // Read a fresh, version-guarded snapshot; never write a stale session selection.
      const versions = new SupabaseScheduleVersionRepository();
      const before = await versions.read();
      const [snapshot, freshContext] = await Promise.all([new SupabaseScheduleRepository().loadSnapshot(),repo.loadContext()]);
      const after = await versions.read();
      if (!before || !after || JSON.stringify(before)!==JSON.stringify(after)) throw Error("Data berubah. Muat ulang jadwal dan coba kembali.");
      const live = buildEffectiveScheduleForDate({date:incidentalDate,schedules:snapshot.schedules,jadwalInsidental:snapshot.jadwalInsidental,logs:snapshot.logs,kalenderAkademik:snapshot.kalenderAkademik}).filter(r=>r.isActive);
      const liveSeed = live.find(r=>slotKey(r)===slotKey(datedSeed));
      const liveTargetSeed = live.find(r=>slotKey(r)===slotKey(mergeTarget[0]));
      if (!liveSeed || !liveTargetSeed) throw Error("Sesi berubah. Muat ulang jadwal.");
      const source = sessionRows(liveSeed,live), target = sessionRows(liveTargetSeed,live);
      const signature = (rows:ScheduleItem[]) => JSON.stringify(rows.map(r=>[slotKey(r),r.mapel,timeForInput(r.mulai),timeForInput(r.selesai),r.ruangan||'',parseScheduleClassMode(r.kelasgabung),teacherNames(r).map(normalizeImportKey).sort(),r.keterangan_khusus||'']).sort((a,b)=>String(a[0]).localeCompare(String(b[0]))));
      if(signature(source)!==signature(datedGroup)||signature(target)!==signature(mergeTarget)) throw Error("Sesi berubah. Muat ulang jadwal sebelum gabung.");
      const reasonFor=(r:ScheduleItem)=>live.find(x=>slotKey(x)===slotKey(r))?.incidentalReason||'';
      const draft=mergeDatedDraft({},incidentalDate,source,target,reasonFor);
      const predicted=effectiveDraftDay(incidentalDate,snapshot.schedules,snapshot.jadwalInsidental,snapshot.logs,snapshot.kalenderAkademik,draft);
      const conflicts=draftConflicts(incidentalDate,predicted,draft);
      const changes=Object.values(draft).map(x=>{
        const r=x.row!; const cls=freshContext.classes.filter(c=>classAvailableOn(c,incidentalDate)&&[c.display_name,c.code].some(n=>normalizeImportKey(n)===normalizeImportKey(x.kelas)));
        if(cls.length!==1)throw Error("Kelas belum unik: "+x.kelas);
        const ids=teacherNames(r).map(n=>{const t=freshContext.teachers.filter(t=>t.is_active!==false&&[t.full_name,t.short_name,t.legacy_name].some(v=>normalizeImportKey(v)===normalizeImportKey(n)));if(t.length!==1)throw Error("Guru belum unik: "+n);return t[0].id;});
        return {schedule_date:x.date,class_id:cls[0].id,period:x.period,clear:false,subject:r.mapel,start_time:r.mulai,end_time:r.selesai,teacher_ids:ids,class_mode:'COMBINED',room_id:r.ruangan||null,room_cleared:!r.ruangan?.trim(),special_note:r.keterangan_khusus||'',reason:x.reason};
      });
      const affected=new Set([...source,...target].map(slotKey));
      const relevantLogs=snapshot.logs.filter(l=>l.tanggal===incidentalDate&&[...source,...target].some(r=>Number(r.jam_ke)===Number(l.jam_ke)&&(normalizeImportKey(r.kelas)===normalizeImportKey(l.kelas)||teacherNames(target[0]).some(n=>[l.guru_izin,l.guru_pengganti].some(v=>normalizeImportKey(n)===normalizeImportKey(v))))));
      const mergedEffective=predicted.filter(r=>affected.has(slotKey(r)));
      const actual=mergedEffective.map(r=>`${r.kelas}: ${r.effectiveTeachers.join(' / ')||'—'}`).join('\n');
      if(!window.confirm(`Gabung ${source.map(r=>r.kelas).join(' + ')} ke ${target.map(r=>r.kelas).join(' + ')} pada ${incidentalDate} JP ${target[0].jam_ke}?\nMapel: ${target[0].mapel}\nTim terjadwal: ${teacherNames(target[0]).join(' / ')}\nRuangan: ${target[0].ruangan||'Belum ditentukan'}\nGuru efektif setelah gabung:\n${actual}\nPerubahan draf lain tidak ikut disimpan. Catatan per kelas dan histori izin/Badal tetap.${relevantLogs.length?'\nAda izin/Badal terkait; periksa guru efektif.':''}${new Set(mergedEffective.map(r=>r.effectiveTeachers.map(normalizeImportKey).sort().join('|'))).size>1?'\nPERHATIAN: tim efektif berbeda antar kelas karena izin/Badal. Sesuaikan Badal jika diperlukan.':''}${conflicts.length?'\nBentrok tersisa: '+conflicts.join('; '):''}\nMaster tidak berubah.`))return;
      await repo.publishWeeklyDraft(changes,after); await onSaved(); onClose();
    }catch(err){setError(err instanceof Error?err.message:String(err));}finally{setBusy(false);}
  };
  const save = async () => {

    if (!context) return;
    if (items.length === 1 && !classId) return setError("Kelas wajib dipilih.");
    if (!subject.trim()) return setError("Mata pelajaran wajib diisi.");
    if (!teacherIds.length) return setError("Minimal satu guru harus dipilih.");
    if (mutationMode === "INCIDENTAL") {
      if (!incidentalDate) return setError("Tanggal perubahan insidental wajib dipilih.");
      if (!dateMatchesScheduleDay(incidentalDate, primary?.hari || "")) return setError(`Tanggal insidental harus jatuh pada hari ${primary?.hari || "yang sama"} agar menggantikan sesi ini, bukan membuat sesi ganda.`);
      if (!datedOnly && !incidentalReason.trim()) return setError("Alasan perubahan insidental wajib diisi.");
      if (useDatedTime) {
        const timeError = validateDatedTimeOverride(startTime, endTime);
        if (timeError) return setError(timeError);
        if (!startTime || !endTime) return setError("Isi kedua jam ketika perubahan waktu aktif.");
      }
    }
    // Master conflicts are blocking; dated incidentals are operational warnings.
    if (mutationMode === "PERMANENT" && hardConflicts.length) return setError("Selesaikan bentrok kelas/ruangan sebelum menyimpan.");
    const allowTeacherConflict = teacherWarnings.length > 0;
    if (allowTeacherConflict && !window.confirm(`Ada ${teacherWarnings.length} warning potensi bentrok guru:

${teacherWarnings.join("\n")}

Tetap simpan perubahan ini?`)) return;
    setBusy(true);
    setError(null);
    try {
      if (mutationMode === "PERMANENT") {
        await repo.updateScheduleMaster({
          scheduleIds: items.map((item) => item.id),
          classId: items.length === 1 ? (classId || null) : null,
          dayOfWeek: day,
          period,
          startTime,
          endTime,
          subject: subject.trim(),
          roomId: roomId || null,
          isCombined: classMode === "COMBINED",
          classMode,
          teacherIds,
          teacherNames: selectedTeachers.map((teacher) => teacher.full_name),
          specialNote: persistedSpecialNote,
          allowTeacherConflict,
        });
      } else {
        const rows = editRows.map((item) => {
          const targetClass = context.classes.find((row) => normalizeImportKey(row.display_name) === normalizeImportKey(item.kelas) || normalizeImportKey(row.code) === normalizeImportKey(item.kelas));
          if (!targetClass) throw new Error(`Kelas ${item.kelas} tidak ditemukan di Master Data.`);
          const existing = incidentals.find((row) => row.tanggal === incidentalDate && Number(row.jam_ke) === Number(item.jam_ke) && normalizeImportKey(row.kelas) === normalizeImportKey(item.kelas));
          return { incidentalId: existing?.id || null, classId: targetClass.id, period: Number(item.jam_ke) };
        });
        await repo.upsertScheduleIncidentalSession({
          rows, scheduleDate: incidentalDate, kind: "OVERRIDE", subject: subject.trim(),
          roomId: roomId || null, isCombined: classMode === "COMBINED", classMode, teacherIds,
          teacherNames: selectedTeachers.map((teacher) => teacher.full_name),
          specialNote: persistedSpecialNote, reason: incidentalReason.trim(), incidentalType, allowTeacherConflict,
          startTime: useDatedTime ? startTime : null, endTime: useDatedTime ? endTime : null,
        });
      }
      await onSaved();
      onClose();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Gagal menyimpan jadwal.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="fixed inset-0 z-[90] flex items-center justify-center bg-slate-950/50 p-4 backdrop-blur-sm">
      <div className="max-h-[92vh] w-full max-w-3xl overflow-y-auto rounded-3xl bg-white shadow-2xl">
        <div className="sticky top-0 z-10 flex items-center justify-between border-b border-slate-200 bg-white/95 p-5 backdrop-blur">
          <div className="flex items-center gap-3"><div className="rounded-xl bg-blue-100 p-2 text-blue-700"><Pencil className="w-5 h-5" /></div><div><h2 className="font-black text-slate-900">Quick Edit Jadwal</h2><p className="text-xs text-slate-500">{items.map((item) => item.kelas).join(" + ")} • pilih perubahan permanen atau hanya satu tanggal.</p></div></div>
          <button onClick={onClose} className="rounded-xl p-2 text-slate-400 hover:bg-slate-100 hover:text-slate-700"><X className="w-5 h-5" /></button>
        </div>

        {loading ? <div className="p-12 text-center text-slate-500"><Loader2 className="mx-auto mb-2 w-5 h-5 animate-spin" />Memuat Master Data...</div> : (
          <div className="space-y-5 p-5">
            {error && <div className="rounded-2xl border border-rose-200 bg-rose-50 p-3 text-sm font-bold text-rose-800">{error}</div>}
            {items.length > 1 && <div className="rounded-2xl border border-emerald-200 bg-emerald-50 p-3 text-xs font-semibold text-emerald-800">Sesi ini terdiri dari {items.length} kelas. Save akan mengubah semua canonical row sesi gabung sekaligus.</div>}

            <div className="rounded-2xl border border-blue-200 bg-blue-50/50 p-4">
              <div className="text-xs font-black uppercase tracking-wide text-blue-700">Jenis Perubahan</div>
              <div className="mt-2 grid gap-2 sm:grid-cols-2">
                <button type="button" disabled={datedOnly} onClick={() => { setMutationMode("PERMANENT"); setStartTime(masterStart); setEndTime(masterEnd); }} className={`rounded-xl border p-3 text-left ${mutationMode === "PERMANENT" ? "border-blue-400 bg-white ring-2 ring-blue-100" : "border-slate-200 bg-white/70"}`}><div className="font-black text-sm text-slate-900">Ubah Jadwal Tetap</div><div className="mt-1 text-xs text-slate-500">Mengubah master dan berlaku pada minggu-minggu berikutnya.</div></button>
                <button type="button" onClick={() => setMutationMode("INCIDENTAL")} className={`rounded-xl border p-3 text-left ${mutationMode === "INCIDENTAL" ? "border-violet-400 bg-white ring-2 ring-violet-100" : "border-slate-200 bg-white/70"}`}><div className="font-black text-sm text-slate-900">Hanya Tanggal Ini</div><div className="mt-1 text-xs text-slate-500">Membuat override insidental; master tidak berubah.</div></button>
              </div>
              {mutationMode === "INCIDENTAL" && <div className="mt-3 grid gap-3 sm:grid-cols-2">
                <Field label={`Tanggal ${primary?.hari || ""}`}><input type="date" value={incidentalDate} disabled={datedOnly} onChange={(e) => setIncidentalDate(e.target.value)} className="input" /></Field>
                <Field label="Tipe Insidental"><input value={incidentalType} onChange={(e) => setIncidentalType(e.target.value)} className="input" /></Field>
                <div className="sm:col-span-2"><Field label="Alasan Perubahan"><input value={incidentalReason} onChange={(e) => setIncidentalReason(e.target.value)} placeholder="Contoh: Guru mengikuti pelatihan / perubahan kegiatan" className="input" /></Field></div>
                <div className="sm:col-span-2 rounded-xl bg-violet-50 px-3 py-2 text-xs font-semibold text-violet-800">Quick Edit insidental mengubah isi sesi pada kelas dan JP yang sama untuk tanggal tersebut. Untuk menambah sesi baru di slot lain, gunakan menu Jadwal Insidental.</div>
              </div>}
            </div>

            <div className="grid gap-4 sm:grid-cols-2">
              <Field label="Kelas">{items.length === 1 ? <SearchableSelect value={classId} onChange={setClassId} disabled={mutationMode === "INCIDENTAL"} placeholder="Cari kelas..." options={[{value: "", label: "— Pilih Kelas —"}, ...(context?.classes.filter((row) => row.is_active !== false && (!row.active_from || (mutationMode === "INCIDENTAL" && row.id===classId))).map((row) => ({value: row.id, label: row.display_name})) || [])]} /> : <div className="rounded-xl border border-slate-200 bg-slate-50 p-2.5 text-sm font-bold text-slate-700">{items.map((item) => item.kelas).join(" + ")}</div>}</Field>
              <Field label="Mata Pelajaran"><input value={subject} onChange={(e) => setSubject(e.target.value)} className="input" /></Field>
              <Field label="Ruangan"><SearchableSelect value={roomId} onChange={setRoomId} placeholder="Cari ruangan..." options={[{value: "", label: "— Tanpa / belum ditentukan —"}, ...(context?.rooms.filter((room) => room.status === "ACTIVE").map((room) => ({value: room.id, label: `${room.name} (${room.id})`})) || [])]} /></Field>
              <Field label="Hari"><SearchableSelect value={String(day)} onChange={(next) => setDay(Number(next))} disabled={mutationMode === "INCIDENTAL"} placeholder="Cari hari..." options={DAY_OPTIONS.map((option) => ({value: String(option.value), label: option.name}))} /></Field>
              <Field label="JP"><SearchableSelect value={String(period)} onChange={(next) => setPeriod(Number(next))} disabled={mutationMode === "INCIDENTAL"} placeholder="Cari JP..." options={[0,1,2,3,4,5,6].map((jp) => ({value: String(jp), label: jp === 0 ? "JP-0 Homeroom" : `JP ${jp}`}))} /></Field>
              <Field label="Mulai"><input type="time" value={startTime} onChange={(e) => setStartTime(e.target.value)} disabled={mutationMode === "INCIDENTAL" && !useDatedTime} className="input disabled:bg-slate-100 disabled:text-slate-500" /></Field>
              <Field label="Selesai"><input type="time" value={endTime} onChange={(e) => setEndTime(e.target.value)} disabled={mutationMode === "INCIDENTAL" && !useDatedTime} className="input disabled:bg-slate-100 disabled:text-slate-500" /></Field>
            </div>

            {mutationMode === "INCIDENTAL" && <label className="flex items-center gap-2 rounded-xl border border-violet-200 bg-violet-50 p-3 text-xs font-semibold text-violet-800">
              <input type="checkbox" checked={useDatedTime} onChange={(e) => setUseDatedTime(e.target.checked)} />
              Atur jam khusus tanggal ini (JP tidak berubah; master tetap). Contoh: JP2 09:20–10:20.
            </label>}

            <div className="grid gap-3 sm:grid-cols-2">
              <label className={`flex items-start gap-3 rounded-2xl border p-3 ${combined ? "border-emerald-200 bg-emerald-50" : "border-slate-200 bg-slate-50"}`}>
                <input type="checkbox" checked={combined} onChange={(e) => { setCombined(e.target.checked); if (e.target.checked) setAlternating(false); }} className="mt-0.5 h-4 w-4" />
                <div><div className="text-sm font-black text-slate-800">Kelas Gabung / Shared Session</div><div className="text-xs text-slate-500">Kelas-kelas pada sesi ini memang belajar bersama pada JP yang sama.</div></div>
              </label>
              <label className={`flex items-start gap-3 rounded-2xl border p-3 ${alternating ? "border-violet-200 bg-violet-50" : "border-slate-200 bg-slate-50"}`}>
                <input type="checkbox" checked={alternating} onChange={(e) => { setAlternating(e.target.checked); if (e.target.checked) setCombined(false); }} className="mt-0.5 h-4 w-4" />
                <div><div className="text-sm font-black text-slate-800">Pelajaran Bergantian / Rotasi</div><div className="text-xs text-slate-500">Untuk mapel/Syaikh yang hanya aktif setiap beberapa minggu, bukan kelas gabung.</div></div>
              </label>
            </div>

            {alternating && (
              <div className="rounded-2xl border border-violet-200 bg-violet-50/60 p-4">
                <Field label="Pola Pergantian">
                  <SearchableSelect
                    value={String(rotationEveryWeeks)}
                    placeholder="Cari pola rotasi..."
                    options={[2,3,4].map((weeks) => ({value: String(weeks), label: `1 kali / ${weeks} minggu`}))}
                    onChange={(value) => {
                      const next = Number(value);
                      setRotationEveryWeeks(next);
                      setSpecialNote((current) => /^\s*(?:1\s*kali\s*\/\s*)?[234]\s*minggu\s*$/i.test(current) || !current.trim() ? `1 kali / ${next} minggu` : current);
                    }}
                  />
                </Field>
                <p className="mt-2 text-xs font-semibold text-violet-700">Mode ini disimpan sebagai <strong>ALTERNATING</strong>, sehingga engine kelas gabung tidak akan menggabungkannya secara otomatis.</p>
              </div>
            )}

            <div className="rounded-2xl border border-slate-200 p-4">
              <div className="flex items-center justify-between"><div><h3 className="font-black text-slate-900">Guru Pengampu</h3><p className="text-xs text-slate-500">Urutan pertama = guru utama.</p></div><span className="text-xs font-bold text-slate-400">{teacherIds.length}/6</span></div>
              <div className="mt-3 space-y-2">{teacherIds.map((teacherId, index) => <div key={`${teacherId}-${index}`} className="flex items-center gap-2"><SearchableSelect className="flex-1" value={teacherId} onChange={(next) => {setSwapChoice(-1);setMergeChoice(-1);setTeacherIds((current) => current.map((value, i) => i === index ? next : value));}} placeholder="Cari nama guru..." options={teacherCandidates.map((candidate) => ({value: candidate.teacher.id, label: scheduleEditorCandidateLabel(candidate) + (mutationMode === "INCIDENTAL" && datedSeed && (swapGroupsByTeacher.get(candidate.teacher.id)?.length || 0)>0 ? " · Swap / Gabung jika satu sesi" : "")}))} /><button onClick={() => { setSwapChoice(-1); setMergeChoice(-1); setTeacherIds((current) => current.filter((_, i) => i !== index)); }} className="rounded-lg bg-rose-50 p-2 text-rose-600"><Trash2 className="w-4 h-4" /></button></div>)}</div>
              {teacherIds.length < 6 && <button onClick={() => { const candidate = teacherCandidates.find((entry) => !teacherIds.includes(entry.teacher.id))?.teacher; if (candidate) { setSwapChoice(-1); setMergeChoice(-1); setTeacherIds((current) => [...current, candidate.id]); } }} className="mt-3 inline-flex items-center gap-1 rounded-lg bg-blue-50 px-3 py-2 text-xs font-black text-blue-700"><Plus className="w-4 h-4" /> Tambah Guru</button>}
            </div>

            {hasSwap && <div className="rounded-xl border border-amber-300 bg-amber-50 p-4 text-sm"><strong>Swap (opsional) · {context?.teachers.find(t=>t.id===removed[0])?.full_name} ↔ {incoming?.full_name}</strong><p>{datedGroup.map(r=>r.kelas).join(" + ")} · {datedSeed?.mapel}</p><label>Penugasan tujuan<select className="input" value={swapTargets.length===1?0:swapChoice} onChange={e=>setSwapChoice(Number(e.target.value))}>{swapTargets.length>1&&<option value={-1}>— Pilih sesi tujuan swap —</option>}{swapTargets.map((g,i)=><option key={i} value={i}>{g.map(r=>r.kelas).join(" + ")} · {g[0].mapel} · JP {g[0].jam_ke}</option>)}</select></label><p>Hanya guru bertukar, mapel dan kelas tetap. {swapTargets.length>1?"Periksa penugasan lain yang masih bentrok.":""}</p><button type="button" disabled={busy||!swapTarget} onClick={()=>void saveSwap()} className="mt-2 rounded-lg border border-amber-500 bg-white px-3 py-2 font-bold">Konfirmasi Swap</button></div>}
            {mergeTargets.length>0 && <div className="rounded-xl border border-emerald-300 bg-emerald-50 p-4 text-sm"><strong>Gabung Kelas</strong><p>Guru tetap mengajar kelas asal. Kelas yang diedit mengikuti mapel, tim guru dan ruangan sesi tujuan.</p><select className="input" value={mergeTargets.length===1?0:mergeChoice} onChange={e=>setMergeChoice(Number(e.target.value))}>{mergeTargets.length>1&&<option value={-1}>— Pilih sesi gabung —</option>}{mergeTargets.map((g,i)=><option key={i} value={i}>{g.map(r=>r.kelas).join(" + ")} · {g[0].mapel} · JP {g[0].jam_ke}</option>)}</select>{mergeTarget&&<p>{datedGroup.map(r=>r.kelas).join(" + ")} + {mergeTarget.map(r=>r.kelas).join(" + ")} · {mergeTarget[0].mapel} · {teacherNames(mergeTarget[0]).join(" / ")} · {mergeTarget[0].ruangan||"Tanpa ruangan"}</p>}<button type="button" disabled={busy||!mergeTarget} onClick={()=>void saveMerge()} className="mt-2 rounded-lg bg-emerald-700 px-3 py-2 font-bold text-white disabled:opacity-40">Gabung</button></div>}
            <Field label="Catatan Khusus"><textarea value={specialNote} onChange={(e) => setSpecialNote(e.target.value)} rows={2} className="input" /></Field>

            {sharedMasterIds.size > 0 && <div className="rounded-xl border border-emerald-200 bg-emerald-50 p-3 text-xs text-emerald-900">
              <strong><T>{"Ruangan bersama — kelas gabung"}</T></strong><p>{allSchedules.filter(row => sharedMasterIds.has(row.id)).map(row => row.kelas).join(" + ")}</p>
              <T>{"Satu sesi dengan mapel, guru, ruangan dan waktu yang sama."}</T>
            </div>}
            {teacherWarnings.length > 0 && <div className="rounded-2xl border border-amber-200 bg-amber-50 p-4">
              <div className="flex items-center gap-2 font-black text-amber-900"><AlertTriangle className="w-5 h-5 text-amber-700" /><span>{teacherWarnings.length} warning potensi bentrok guru</span></div>
              <ul className="mt-2 list-disc space-y-1 pl-5 text-xs font-semibold text-amber-800">{teacherWarnings.map((warning) => <li key={warning}>{warning}</li>)}</ul>
              <p className="mt-2 text-xs text-amber-700">{mutationMode === "INCIDENTAL" ? "Dihitung dari jadwal efektif tanggal yang dipilih (termasuk Kalender Akademik dan izin/badal). " : "Dihitung dari jadwal master mingguan. "}Warning tidak mengunci editor; admin dapat menyimpan setelah konfirmasi.</p>
            </div>}

            <div className={`rounded-2xl border p-4 ${hardConflicts.length ? (mutationMode === "INCIDENTAL" ? "border-amber-200 bg-amber-50" : "border-rose-200 bg-rose-50") : "border-emerald-200 bg-emerald-50"}`}>
              <div className="flex items-center gap-2 font-black">{hardConflicts.length ? <AlertTriangle className="w-5 h-5 text-rose-700" /> : <CheckCircle2 className="w-5 h-5 text-emerald-700" />}<span className={hardConflicts.length ? "text-rose-900" : "text-emerald-900"}>{hardConflicts.length ? `${hardConflicts.length} potensi bentrok kelas/ruangan ${mutationMode === "INCIDENTAL" ? "(warning, tetap bisa disimpan)" : "(blocking)"}` : "Pre-save validation aman"}</span></div>
              {hardConflicts.length > 0 && <ul className="mt-2 list-disc space-y-1 pl-5 text-xs font-semibold text-rose-800">{hardConflicts.map((conflict) => <li key={conflict}>{conflict}</li>)}</ul>}
              {mutationMode === "PERMANENT" && combined && hardConflicts.length > 0 && <p className="mt-2 text-xs text-slate-700"><T>{"Untuk berbagi ruangan, pastikan semua kelas gabung memiliki mapel, tim guru, JP dan jam yang sama."}</T></p>}
            </div>

            <div className="flex justify-end gap-2 border-t border-slate-100 pt-4"><button onClick={onClose} className="rounded-xl border border-slate-200 px-4 py-2 text-sm font-bold text-slate-600"><T>{"Batal"}</T></button><button onClick={() => void save()} disabled={busy || (mutationMode === "PERMANENT" && hardConflicts.length > 0)} className="inline-flex items-center gap-2 rounded-xl bg-blue-700 px-5 py-2.5 text-sm font-black text-white disabled:bg-slate-300">{busy ? <Loader2 className="w-4 h-4 animate-spin" /> : <Save className="w-4 h-4" />} {mutationMode === "INCIDENTAL" ? "Simpan Hanya Tanggal Ini" : "Simpan Jadwal Tetap"}</button></div>
          </div>
        )}
      </div>
      <style>{`.input{width:100%;border:1px solid #e2e8f0;border-radius:.75rem;padding:.65rem .8rem;font-size:.875rem;background:white;outline:none}.input:focus{border-color:#3b82f6;box-shadow:0 0 0 3px rgba(59,130,246,.1)}`}</style>
    </div>
  );
};

const Field: React.FC<{ label: string; children: React.ReactNode }> = ({ label, children }) => <label className="block"><span className="mb-1.5 block text-xs font-black uppercase tracking-wide text-slate-500">{label}</span>{children}</label>;
