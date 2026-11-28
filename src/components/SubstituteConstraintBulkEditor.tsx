import React, { useMemo, useState } from "react";
import { AlertTriangle, CheckSquare, Loader2, Save, Search, Square, Users, X } from "lucide-react";
import {
  filterBulkTeachers,
  previewBulkRestrictions,
  restrictionsOverlap,
  draftToWindow,
  validateBulkDraft,
  type BulkConflictMode,
  type BulkPreviewRow,
  type BulkRestrictionDraft,
  type BulkTeacherFilter,
  type ExistingRestriction,
} from "../domain/substituteConstraintBulk";
import type { OperationalTeacherRow, SubstituteConstraintAdminRow } from "../infrastructure/repositories/operationalRulesRepository";

const DAYS = [
  [1, "Senin"], [2, "Selasa"], [3, "Rabu"], [4, "Kamis"], [5, "Jumat"], [6, "Sabtu"], [7, "Minggu"],
] as const;

function dateLabel(value?: string | null): string {
  if (!value) return "-";
  const parts = value.split("-");
  return parts.length === 3 ? `${parts[2]}/${parts[1]}/${parts[0]}` : value;
}

function describeRule(rule: ExistingRestriction): string {
  const jp = `JP ${rule.period_start}–${rule.period_end}`;
  if (rule.constraint_type === "DATE") return `${dateLabel(rule.specific_date)} • ${jp}`;
  const day = DAYS.find(([value]) => value === rule.day_of_week)?.[1] || "Setiap hari";
  const validity = rule.valid_from || rule.valid_until ? ` • ${dateLabel(rule.valid_from)} – ${dateLabel(rule.valid_until)}` : "";
  return `Mingguan ${day}${validity} • ${jp}`;
}

interface Props {
  teachers: OperationalTeacherRow[];
  existingRows: SubstituteConstraintAdminRow[];
  /** Active OFFICIAL_DUTY badal records per rule id (shown before "Timpa"). */
  officialBadalCountByRule: ReadonlyMap<string, number>;
  canManage: boolean;
  saving: boolean;
  onSubmit: (teacherIds: string[], draft: BulkRestrictionDraft, mode: BulkConflictMode) => Promise<boolean>;
}

const inputClass = "mt-1 w-full border border-slate-200 rounded-xl px-3 py-2.5 text-sm bg-white";

/** HF10 Input Massal: one rule, many teachers, one transaction. */
export const SubstituteConstraintBulkEditor: React.FC<Props> = ({
  teachers, existingRows, officialBadalCountByRule, canManage, saving, onSubmit,
}) => {
  const [kind, setKind] = useState<"DATE" | "WEEKLY">("DATE");
  const [specificDate, setSpecificDate] = useState("");
  const [dayOfWeek, setDayOfWeek] = useState(3);
  const [periodStart, setPeriodStart] = useState(0);
  const [periodEnd, setPeriodEnd] = useState(6);
  const [validFrom, setValidFrom] = useState("");
  const [validUntil, setValidUntil] = useState("");
  const [reason, setReason] = useState("");
  const [overrideAllowed, setOverrideAllowed] = useState(false);
  const [blocksNormalTeaching, setBlocksNormalTeaching] = useState(false);
  const [requiresBadal, setRequiresBadal] = useState(false);
  const [selected, setSelected] = useState<Set<string>>(() => new Set<string>());
  const [filter, setFilter] = useState<BulkTeacherFilter>({ query: "", gender: "ALL", level: "ALL", cluster: "ALL" });
  const [problem, setProblem] = useState("");
  const [preview, setPreview] = useState<BulkPreviewRow[] | null>(null);

  const draft: BulkRestrictionDraft = {
    kind, specificDate, dayOfWeek, validFrom, validUntil, periodStart, periodEnd, reason,
    overrideAllowed, blocksNormalTeaching, requiresBadal: blocksNormalTeaching && requiresBadal,
  };

  // Explicit string typing: some TS setups infer `unknown` for spread Sets (TS2339).
  const clusters = useMemo<string[]>(() => Array.from(new Set<string>(teachers.map((t) => String(t.subject_cluster || "").trim()).filter(Boolean)))
    .sort((a: string, b: string) => a.localeCompare(b, "id-ID")), [teachers]);
  const visibleTeachers = useMemo(() => filterBulkTeachers(teachers, filter), [teachers, filter]);
  const activeRules = useMemo(() => existingRows.filter((row) => row.is_active && !row.deleted_at) as ExistingRestriction[], [existingRows]);
  // Live hint in the checklist; the preview and the server re-check authoritatively.
  const conflictingTeacherIds = useMemo(() => {
    const ready = kind === "DATE" ? Boolean(specificDate) : true;
    if (!ready || periodEnd < periodStart) return new Set<string>();
    const target = draftToWindow({ kind, specificDate, dayOfWeek, validFrom, validUntil, periodStart, periodEnd, reason: "" });
    return new Set<string>(activeRules.filter((rule) => restrictionsOverlap(target, rule)).map((rule) => rule.teacher_id));
  }, [activeRules, kind, specificDate, dayOfWeek, validFrom, validUntil, periodStart, periodEnd]);
  const teacherName = useMemo(() => new Map(teachers.map((t) => [t.id, t.full_name])), [teachers]);

  const toggle = (id: string) => setSelected((current) => {
    const next = new Set<string>(current);
    if (next.has(id)) next.delete(id); else next.add(id);
    return next;
  });
  const selectVisible = () => setSelected((current) => new Set<string>([...Array.from<string>(current), ...visibleTeachers.map((t) => t.id)]));
  const clearSelection = () => setSelected(new Set<string>());

  const check = () => {
    const issue = validateBulkDraft(draft, selected.size);
    setProblem(issue || "");
    if (issue) return;
    setPreview(previewBulkRestrictions(Array.from<string>(selected), teachers, activeRules, draft));
  };

  const conflicts = preview?.filter((row) => row.conflicts.length > 0) || [];
  const conflictRules = conflicts.flatMap((row) => row.conflicts);
  const weeklyConflicts = conflictRules.filter((rule) => rule.constraint_type === "WEEKLY").length;
  const badalAtRisk = conflictRules.reduce((sum, rule) => sum + (officialBadalCountByRule.get(rule.id) || 0), 0);

  const submit = async (mode: BulkConflictMode) => {
    if (!preview) return;
    const ok = await onSubmit(preview.map((row) => row.teacherId), draft, mode);
    if (ok) setPreview(null);
  };

  return (
    <section className="rounded-3xl border border-slate-200 bg-white p-5 shadow-sm space-y-5">
      <div>
        <h2 className="font-black text-lg flex items-center gap-2"><Users className="w-5 h-5 text-red-600" /> Input Massal</h2>
        <p className="text-xs text-slate-500">Isi aturan sekali, lalu centang guru yang terkena. Setiap guru mendapat restriksi sendiri; semua disimpan dalam satu transaksi.</p>
      </div>

      <div className="grid md:grid-cols-2 xl:grid-cols-4 gap-3">
        <label><span className="text-xs font-bold text-slate-600">Jenis Aturan</span><select value={kind} onChange={(e) => setKind(e.target.value as "DATE" | "WEEKLY")} className={inputClass}><option value="DATE">Tanggal Tertentu</option><option value="WEEKLY">Mingguan</option></select></label>
        <label><span className="text-xs font-bold text-slate-600">Level</span><select value={overrideAllowed ? "SOFT" : "HARD"} onChange={(e) => setOverrideAllowed(e.target.value === "SOFT")} className={inputClass}><option value="HARD">HARD BLOCK • tidak bisa dipilih</option><option value="SOFT">WARNING • masih bisa override</option></select></label>
        {kind === "DATE" ? (
          <label><span className="text-xs font-bold text-slate-600">Tanggal</span><input type="date" value={specificDate} onChange={(e) => setSpecificDate(e.target.value)} className={inputClass} /></label>
        ) : (
          <label><span className="text-xs font-bold text-slate-600">Hari</span><select value={dayOfWeek} onChange={(e) => setDayOfWeek(Number(e.target.value))} className={inputClass}>{DAYS.map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select></label>
        )}
        <div className="grid grid-cols-[1fr_1fr_auto] gap-2 items-end">
          <label><span className="text-xs font-bold text-slate-600">JP Mulai</span><select value={periodStart} onChange={(e) => setPeriodStart(Number(e.target.value))} className={inputClass}>{Array.from({ length: 7 }, (_, i) => <option key={i} value={i}>JP {i}</option>)}</select></label>
          <label><span className="text-xs font-bold text-slate-600">JP Selesai</span><select value={periodEnd} onChange={(e) => setPeriodEnd(Number(e.target.value))} className={inputClass}>{Array.from({ length: 7 }, (_, i) => <option key={i} value={i}>JP {i}</option>)}</select></label>
          <button type="button" onClick={() => { setPeriodStart(0); setPeriodEnd(6); }} className="border border-slate-200 rounded-xl px-3 py-2.5 text-xs font-bold hover:bg-slate-50">0–6</button>
        </div>
        {kind === "WEEKLY" && <>
          <label><span className="text-xs font-bold text-slate-600">Berlaku Mulai (opsional)</span><input type="date" value={validFrom} onChange={(e) => setValidFrom(e.target.value)} className={inputClass} /></label>
          <label><span className="text-xs font-bold text-slate-600">Berlaku Sampai (opsional)</span><input type="date" value={validUntil} onChange={(e) => setValidUntil(e.target.value)} className={inputClass} /></label>
        </>}
        <label className={`md:col-span-2 xl:col-span-4 flex items-start gap-3 rounded-2xl border p-3 cursor-pointer ${blocksNormalTeaching ? "border-rose-300 bg-rose-50" : "border-slate-200 bg-slate-50"}`}>
          <input type="checkbox" checked={blocksNormalTeaching} onChange={(e) => { setBlocksNormalTeaching(e.target.checked); if (!e.target.checked) setRequiresBadal(false); }} className="mt-0.5 h-4 w-4 accent-rose-600" />
          <span><span className="block text-sm font-black text-slate-900">Guru juga tidak bisa mengajar jadwal normal</span><span className="mt-0.5 block text-xs text-slate-500">Untuk panitia/kegiatan yang membuat guru benar-benar meninggalkan kelas.</span></span>
        </label>
        <label className={`md:col-span-2 xl:col-span-4 flex items-start gap-3 rounded-2xl border p-3 ${!blocksNormalTeaching ? "border-slate-200 bg-slate-100 cursor-not-allowed" : requiresBadal ? "border-indigo-300 bg-indigo-50 cursor-pointer" : "border-slate-200 bg-slate-50 cursor-pointer"}`}>
          <input type="checkbox" disabled={!blocksNormalTeaching} checked={blocksNormalTeaching && requiresBadal} onChange={(e) => setRequiresBadal(e.target.checked)} className="mt-0.5 h-4 w-4 accent-indigo-600 disabled:cursor-not-allowed" />
          <span className={!blocksNormalTeaching ? "opacity-60" : ""}><span className="block text-sm font-black text-slate-900">Kebutuhan Badal (Tugas Resmi Sekolah)</span><span className="mt-1 block text-xs text-slate-600">{blocksNormalTeaching ? "Setiap guru menjadi satu aturan tersendiri; badalnya ditentukan per guru dari Daftar Restriksi." : "Aktifkan 'Guru juga tidak bisa mengajar jadwal normal' terlebih dahulu."}</span></span>
        </label>
        <label className="md:col-span-2 xl:col-span-4"><span className="text-xs font-bold text-slate-600">Alasan / Kegiatan</span><input value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Contoh: Panitia Outing Class" className={inputClass} /></label>
      </div>

      <div className="rounded-2xl border border-slate-200 bg-slate-50 p-4 space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h3 className="font-black text-sm text-slate-900">Pilih Guru <span className="ml-1 rounded-lg bg-red-100 px-2 py-0.5 text-xs text-red-800">{selected.size} dipilih</span></h3>
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={selectVisible} disabled={visibleTeachers.length === 0} className="rounded-xl border border-slate-200 bg-white px-3 py-2 text-xs font-bold hover:bg-slate-100 disabled:opacity-40 flex items-center gap-1"><CheckSquare className="w-4 h-4" /> Pilih semua hasil filter ({visibleTeachers.length})</button>
            <button type="button" onClick={clearSelection} disabled={selected.size === 0} className="rounded-xl border border-slate-200 bg-white px-3 py-2 text-xs font-bold hover:bg-slate-100 disabled:opacity-40 flex items-center gap-1"><Square className="w-4 h-4" /> Kosongkan pilihan</button>
          </div>
        </div>
        <div className="grid sm:grid-cols-2 xl:grid-cols-4 gap-2">
          <label className="relative sm:col-span-2 xl:col-span-1"><Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-slate-400" /><input value={filter.query} onChange={(e) => setFilter({ ...filter, query: e.target.value })} placeholder="Cari nama guru..." aria-label="Cari nama guru" className="w-full border border-slate-200 rounded-xl pl-9 pr-3 py-2.5 text-sm bg-white" /></label>
          <select aria-label="Filter gender" value={filter.gender} onChange={(e) => setFilter({ ...filter, gender: e.target.value as BulkTeacherFilter["gender"] })} className="border border-slate-200 rounded-xl px-3 py-2.5 text-sm bg-white"><option value="ALL">Ikhwan & Akhwat</option><option value="IKHWAN">Ikhwan</option><option value="AKHWAT">Akhwat</option></select>
          <select aria-label="Filter jenjang" value={filter.level} onChange={(e) => setFilter({ ...filter, level: e.target.value as BulkTeacherFilter["level"] })} className="border border-slate-200 rounded-xl px-3 py-2.5 text-sm bg-white"><option value="ALL">Semua jenjang</option><option value="SD">SD</option><option value="SMP">SMP</option><option value="SMA">SMA</option></select>
          <select aria-label="Filter rumpun" value={filter.cluster} onChange={(e) => setFilter({ ...filter, cluster: e.target.value })} className="border border-slate-200 rounded-xl px-3 py-2.5 text-sm bg-white"><option value="ALL">Semua rumpun</option>{clusters.map((cluster) => <option key={cluster} value={cluster}>{cluster}</option>)}</select>
        </div>
        <div className="max-h-80 overflow-y-auto rounded-xl border border-slate-200 bg-white p-2 grid sm:grid-cols-2 xl:grid-cols-3 gap-1">
          {visibleTeachers.length === 0 ? <div className="p-4 text-sm text-slate-400 sm:col-span-2 xl:col-span-3">Tidak ada guru yang cocok dengan filter.</div> : visibleTeachers.map((teacher) => (
            <label key={teacher.id} className={`flex items-start gap-2 rounded-lg px-2 py-2 text-sm cursor-pointer ${selected.has(teacher.id) ? "bg-red-50" : "hover:bg-slate-50"}`}>
              <input type="checkbox" checked={selected.has(teacher.id)} onChange={() => toggle(teacher.id)} className="mt-0.5 h-4 w-4 accent-red-600" />
              <span className="min-w-0"><span className="font-semibold text-slate-800 break-words">{teacher.full_name}</span>
                {conflictingTeacherIds.has(teacher.id) && <span className="ml-1 rounded bg-amber-100 px-1.5 py-0.5 text-[10px] font-black text-amber-800">SUDAH ADA RESTRIKSI</span>}</span>
            </label>
          ))}
        </div>
        {selected.size > 0 && <div className="flex flex-wrap gap-1.5">
          {Array.from<string>(selected).map((id) => <span key={id} className="inline-flex items-center gap-1 rounded-lg border border-red-200 bg-white px-2 py-1 text-xs font-semibold text-slate-700">{teacherName.get(id) || id}<button type="button" aria-label={`Hapus ${teacherName.get(id) || id}`} onClick={() => toggle(id)} className="text-slate-400 hover:text-red-600"><X className="w-3.5 h-3.5" /></button></span>)}
        </div>}
      </div>

      {problem && <div role="alert" className="rounded-xl border border-red-200 bg-red-50 px-3 py-2 text-sm font-semibold text-red-800">{problem}</div>}
      <div className="flex justify-end">
        <button type="button" disabled={!canManage || saving} onClick={check} className="px-5 py-3 rounded-xl bg-red-600 hover:bg-red-700 disabled:opacity-40 text-white font-black flex items-center gap-2">{saving ? <Loader2 className="w-4 h-4 animate-spin" /> : <Save className="w-4 h-4" />} Periksa & Simpan ({selected.size} guru)</button>
      </div>

      {preview && <div className="fixed inset-0 z-[90] bg-slate-950/60 p-3 sm:p-6 overflow-y-auto" role="dialog" aria-modal="true" aria-label="Konfirmasi Input Massal">
        <div className="max-w-2xl mx-auto my-6 rounded-2xl bg-white shadow-2xl p-5 space-y-4">
          {conflicts.length === 0 ? <>
            <h3 className="text-lg font-black text-slate-900">Buat restriksi untuk {preview.length} guru?</h3>
            <p className="text-sm text-slate-600"><strong>{reason.trim()}</strong> • {describeRule({ ...draftToWindow(draft), id: "", teacher_id: "", reason: "", is_active: true })}{overrideAllowed ? " • WARNING" : " • HARD BLOCK"}</p>
            <ul className="max-h-60 overflow-y-auto rounded-xl border border-slate-200 divide-y text-sm">{preview.map((row) => <li key={row.teacherId} className="px-3 py-2">{row.teacherName}</li>)}</ul>
            <div className="flex flex-wrap justify-end gap-2">
              <button type="button" disabled={saving} onClick={() => setPreview(null)} className="px-4 py-2.5 rounded-xl border border-slate-200 font-bold text-sm">Batal</button>
              <button type="button" disabled={saving} onClick={() => void submit("STRICT")} className="px-4 py-2.5 rounded-xl bg-red-600 text-white font-black text-sm flex items-center gap-2">{saving && <Loader2 className="w-4 h-4 animate-spin" />} Simpan {preview.length} restriksi</button>
            </div>
          </> : <>
            <h3 className="text-lg font-black text-slate-900 flex items-center gap-2"><AlertTriangle className="w-5 h-5 text-amber-600" /> {conflicts.length} dari {preview.length} guru sudah punya restriksi yang bentrok</h3>
            <ul className="max-h-72 overflow-y-auto rounded-xl border border-amber-200 divide-y divide-amber-100 text-sm">
              {conflicts.map((row) => <li key={row.teacherId} className="px-3 py-2">
                <div className="font-bold text-slate-900">{row.teacherName}</div>
                {row.conflicts.map((rule) => <div key={rule.id} className="mt-1 text-xs text-slate-600 flex flex-wrap items-center gap-1">
                  <span>{describeRule(rule)} • {rule.reason}</span>
                  {rule.constraint_type === "WEEKLY" && <span className="rounded bg-amber-100 px-1.5 py-0.5 text-[10px] font-black text-amber-800">MINGGUAN</span>}
                  {(officialBadalCountByRule.get(rule.id) || 0) > 0 && <span className="rounded bg-indigo-100 px-1.5 py-0.5 text-[10px] font-black text-indigo-800">{officialBadalCountByRule.get(rule.id)} BADAL TUGAS RESMI</span>}
                </div>)}
              </li>)}
            </ul>
            <div className="grid gap-2 text-xs text-slate-600">
              <div><strong className="text-slate-900">Lewati</strong>: buat {preview.length - conflicts.length} restriksi untuk guru yang tidak bentrok; restriksi lama tetap utuh.</div>
              <div><strong className="text-slate-900">Timpa</strong>: nonaktifkan {conflictRules.length} restriksi lama (bisa diaktifkan lagi), lalu buat {preview.length} restriksi baru.
                {weeklyConflicts > 0 && <span className="block text-amber-700 font-semibold">{weeklyConflicts} restriksi lama adalah aturan mingguan; seluruh aturan mingguan itu ikut nonaktif.</span>}
                {badalAtRisk > 0 && <span className="block text-rose-700 font-semibold">{badalAtRisk} badal tugas resmi dari restriksi lama akan dibatalkan.</span>}</div>
              <div><strong className="text-slate-900">Batal</strong>: tidak ada yang disimpan; pilihan Anda tetap.</div>
            </div>
            <div className="flex flex-wrap justify-end gap-2">
              <button type="button" disabled={saving} onClick={() => setPreview(null)} className="px-4 py-2.5 rounded-xl border border-slate-200 font-bold text-sm">Batal</button>
              <button type="button" disabled={saving || preview.length === conflicts.length} onClick={() => void submit("SKIP")} className="px-4 py-2.5 rounded-xl border border-slate-300 bg-slate-100 font-black text-sm disabled:opacity-40">Lewati ({preview.length - conflicts.length})</button>
              <button type="button" disabled={saving} onClick={() => void submit("OVERWRITE")} className="px-4 py-2.5 rounded-xl bg-red-600 text-white font-black text-sm flex items-center gap-2">{saving && <Loader2 className="w-4 h-4 animate-spin" />} Timpa ({preview.length})</button>
            </div>
          </>}
        </div>
      </div>}
    </section>
  );
};
