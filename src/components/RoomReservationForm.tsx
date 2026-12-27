import React, { useMemo, useState } from "react";
import { AlertTriangle, CheckCircle2 } from "lucide-react";
import type { JadwalInsidentalItem, KalenderAkademikItem, LogIzinItem, ScheduleItem, Teacher } from "../types";
import type { RoomRequestInput } from "../infrastructure/repositories/roomEventReservationsRepository";
import { jpRangeLabel, reservationMessage, teacherLessonsOnDate } from "../domain/roomReservation";
import { DashboardTeacherSearch } from "./ui/DashboardTeacherSearch";
import { T } from "../i18n/LanguageProvider";

interface Props {
  roomId: string;
  date: string;
  period: number;
  /** Last JP that is still empty in a row after the tapped one. */
  lastFreePeriod: number;
  teachers: Teacher[];
  /** The name already searched in the app. Changing it here does not change the app's name. */
  selectedTeacher: string;
  schedules: ScheduleItem[];
  jadwalInsidental: JadwalInsidentalItem[];
  logs: LogIzinItem[];
  kalenderAkademik: KalenderAkademikItem[];
  onSubmit: (input: RoomRequestInput) => Promise<void>;
  onClose: () => void;
}

const FIELD = "mt-1 w-full rounded-xl border border-slate-300 bg-white px-3 py-2.5 text-sm font-semibold text-slate-900 outline-none focus:border-blue-500";

export function RoomReservationForm({ roomId, date, period, lastFreePeriod, teachers, selectedTeacher, schedules, jadwalInsidental, logs, kalenderAkademik, onSubmit, onClose }: Props) {
  const lessonsOf = (name: string) => teacherLessonsOnDate(name, { date, schedules, jadwalInsidental, logs, kalenderAkademik });
  const [teacher, setTeacher] = useState(() => teachers.some(item => item.nama === selectedTeacher) ? selectedTeacher : "");
  const lessons = useMemo(() => lessonsOf(teacher), [teacher, date, schedules, jadwalInsidental, logs, kalenderAkademik]);
  const [to, setTo] = useState(period);
  const [kelas, setKelas] = useState(() => lessons[period]?.kelas || "");
  const [title, setTitle] = useState(() => lessons[period]?.mapel || "");
  const [note, setNote] = useState("");
  const [sending, setSending] = useState(false);
  const [sent, setSent] = useState(false);
  const [error, setError] = useState("");

  const chooseTeacher = (name: string) => {
    const lesson = lessonsOf(name)[period];
    setTeacher(name);
    setKelas(lesson?.kelas || "");
    setTitle(lesson?.mapel || "");
  };
  const range = Array.from({ length: to - period + 1 }, (_, index) => period + index);
  const withoutLesson = teacher ? range.filter(jp => !lessons[jp]) : [];

  const send = async (event: React.FormEvent) => {
    event.preventDefault();
    if (sending) return;
    if (!teacher) { setError("Pilih nama guru dulu."); return; }
    if (title.trim().length < 3) { setError("Isi mapel atau kegiatan dulu."); return; }
    setSending(true); setError("");
    try {
      await onSubmit({ roomId, date, from: period, to, teacher, title, kelas, note });
      setSent(true);
    } catch (err) {
      setError(reservationMessage(err instanceof Error ? err.message : String(err)));
    } finally { setSending(false); }
  };

  if (sent) return (
    <div role="status" className="py-6 text-center space-y-3">
      <CheckCircle2 className="w-10 h-10 text-emerald-500 mx-auto" />
      <p className="text-sm font-bold text-slate-800"><T>{"Permintaan terkirim"}</T></p>
      <p className="text-xs text-slate-600 max-w-xs mx-auto"><T>{"Kotak ini sekarang abu-abu. Ruangan resmi menjadi milik Anda setelah admin menerima."}</T></p>
      <button type="button" onClick={onClose} className="rounded-xl bg-slate-900 px-5 py-2.5 text-sm font-bold text-white"><T>{"Tutup"}</T></button>
    </div>
  );

  return (
    <form onSubmit={send} className="space-y-3 text-xs font-bold text-slate-700">
      <div>
        <span className="mb-1 block"><T>{"Nama guru"}</T></span>
        <DashboardTeacherSearch teachers={teachers} selectedTeacher={teacher} onSelectTeacher={chooseTeacher} placeholder="Cari nama guru" />
      </div>
      {withoutLesson.length > 0 && (
        <p id="reservation-no-lesson" className="flex items-start gap-2 rounded-xl border border-yellow-300 bg-yellow-50 p-2.5 font-medium text-yellow-900">
          <AlertTriangle className="mt-0.5 h-4 w-4 shrink-0" />
          <span>Guru ini tidak punya jadwal mengajar di JP {withoutLesson.join(", ")}. Reservasi tetap bisa dikirim.</span>
        </p>
      )}
      <div className="grid grid-cols-2 gap-3">
        <label><T>{"Jam pelajaran"}</T>
          <select value={to} onChange={event => setTo(Number(event.target.value))} disabled={lastFreePeriod <= period} className={FIELD}>
            {Array.from({ length: Math.max(1, lastFreePeriod - period + 1) }, (_, index) => period + index)
              .map(jp => <option key={jp} value={jp}>{jpRangeLabel(period, jp)}</option>)}
          </select>
        </label>
        <label><T>{"Kelas"}</T>
          <input value={kelas} onChange={event => setKelas(event.target.value)} maxLength={60} placeholder="Boleh kosong" className={FIELD} />
        </label>
      </div>
      <label className="block"><T>{"Mapel / kegiatan"}</T>
        <input value={title} onChange={event => setTitle(event.target.value)} maxLength={120} placeholder="Contoh: Praktikum IPA" className={FIELD} />
      </label>
      <label className="block"><T>{"Catatan untuk admin"}</T>
        <input value={note} onChange={event => setNote(event.target.value)} maxLength={300} placeholder="Boleh kosong" className={FIELD} />
      </label>
      {error && <p role="alert" className="rounded-xl border border-rose-300 bg-rose-50 p-2.5 text-rose-800">{error}</p>}
      <div className="flex justify-end gap-2 pt-1">
        <button type="button" onClick={onClose} className="rounded-xl border border-slate-300 bg-white px-4 py-2.5 text-sm text-slate-700"><T>{"Batal"}</T></button>
        <button type="submit" disabled={sending} className="rounded-xl bg-blue-700 px-5 py-2.5 text-sm text-white disabled:opacity-60">{sending ? "Mengirim…" : <T>{"Kirim Reservasi"}</T>}</button>
      </div>
    </form>
  );
}
