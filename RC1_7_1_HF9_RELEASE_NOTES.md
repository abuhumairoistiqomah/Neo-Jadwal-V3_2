# E-JADWAL V3.20 RC1.7.1 HF9 — Tampilan Ramah Pengguna (Quick Wins)

## Baseline
RC1.7.1 HF7.5 + migration HF8 (`202611250001_v3_20_rc1_7_1_hf8_schedule_version_storage.sql`, sudah disertakan).
**HF9 sendiri tidak memerlukan migration baru.** Tidak ada perubahan SQL, RPC, hak akses, route ID, atau nilai yang disimpan di database.

## Ringkasan perubahan
1. **Menu admin disembunyikan dari tamu.** Guru (tanpa login) hanya melihat menu miliknya. Menu admin muncul setelah Login Staf. Kartu "Akses Fitur Khusus Admin Terkunci" di Dashboard tamu dihapus.
2. **Login Staf.** Saklar di bawah sidebar (desktop, sidebar ringkas, dan menu HP) kini berlabel "Login Staf" / "Mode Staf Aktif". Tombol duplikat "Rute Login (/admin)" di footer dihapus. Alamat `/admin`, `#admin`, `?admin=true`, `?role=admin` tetap membuka jendela login. Sesi login tetap diingat per perangkat seperti sebelumnya.
3. **Teks pengembang dihapus dari layar pengguna.** Label versi (V3.12.5, V3.13.3, V3.19 RC4, V3.20, Shadow preview V3.10) diganti kalimat biasa. "Refresh Supabase" → "Muat Ulang Data".
4. **Satu istilah: Badal.** Menu "Input Inval (Admin)" → "Input Badal"; "List Badal Pengajuan Badal" → "Daftar Badal dari Izin" (menu + judul halaman).
5. **Status dalam bahasa guru.** Layar sukses pengajuan menampilkan "Menunggu persetujuan" / "Disetujui" alih-alih SUBMITTED/APPROVED. Nilai di database tetap sama. Dua teks di Persetujuan Izin tidak lagi memakai SUBMITTED/WAITING/coverage.
6. **Form Ajukan Izin — cari nama guru.** Dropdown biasa diganti `SearchableSelect` (ketik beberapa huruf untuk mencari).
7. **Form Ajukan Izin — tugas tidak hilang semua.** Bila jadwal efektif berubah saat guru mengisi, hanya JP yang benar-benar berubah yang dikosongkan; pesan menyebutkan JP mana. Isian JP lain tetap tersimpan. Pengaman lama tetap berlaku: tugas tidak pernah terbawa ke kelas/mapel yang berbeda.
8. Terjemahan Inggris dan Arab untuk semua label baru.

## File berubah (dibanding HF7.5)
1. `src/App.tsx`
2. `src/components/Dashboard.tsx`
3. `src/components/LeaveRequestForm.tsx`
4. `src/components/LeaveApprovalAdmin.tsx`
5. `src/components/LateTaskCompletion.tsx`
6. `src/components/ApprovedLeaveMaintenanceAdmin.tsx`
7. `src/components/InputGuruPengganti.tsx`
8. `src/components/ManagementAnalytics.tsx`
9. `src/components/OperationalCalendarV319Admin.tsx`
10. `src/components/TeacherV319OperationalSummary.tsx`
11. `src/components/SupabaseInvalCutover.tsx`
12. `src/components/IncidentalCopyPanel.tsx`, `IncidentalScheduleAdmin.tsx`, `SyaikhScheduleMassImporter.tsx`, `SyaikhAlternatingLegacyImporter.tsx` (teks "Muat Ulang Data")
13. `src/i18n/translations.ts`
14. `src/__tests__/v3-16-3-reminder-navigation-ux.test.ts` (label baru)
15. `src/__tests__/v3-20-rc1-7-1-hf9-user-friendly.test.ts` (baru)
16. `package.json` (tes HF9 masuk `npm test` dan `npm run test:320`)
17. `supabase/migrations/202611250001_v3_20_rc1_7_1_hf8_schedule_version_storage.sql` (HF8, disertakan agar paket lengkap)
18. `TRACE_V3_20_RC1_7_1_HF9_USER_FRIENDLY.md`, `RC1_7_1_HF9_RELEASE_NOTES.md` (baru)

## Pemeriksaan lingkungan pembuat paket
- Seluruh daftar `npm test` dijalankan dengan Node 22 (strip-types) pada kode asli HF7.5 dan HF9: **hasil identik**, ditambah 5/5 tes HF9 lolos. Empat file tes yang gagal di lingkungan ini juga gagal pada kode asli (dua butuh paket npm yang tidak terpasang, dua sudah gagal sebelum HF9).
- Pemeriksaan sintaks TypeScript untuk semua file yang berubah: lolos.
- HF9.1: `LateTaskCompletion.tsx` diberi tipe eksplisit pada `dailyGroups` agar `npm run lint` lolos walaupun `src/domain/taskRecovery.ts` lokal masih versi lama (non-generic).
- `npm ci` / `npm run lint` / `npm run build` **belum** bisa dijalankan karena registry npm tidak dapat dijangkau. Wajib dijalankan di komputer/staging sebelum deploy.

## UAT setelah instalasi (staging)
1. Buka E-Jadwal tanpa login → sidebar hanya berisi menu guru, tidak ada tulisan "Lock".
2. Klik saklar **Login Staf** → login ADMIN/WAKASEK → semua menu admin muncul. Tutup lalu buka lagi tab → tetap login.
3. Matikan saklar → kembali ke tampilan guru.
4. Ajukan Izin → ketik 3 huruf nama guru → nama muncul dan bisa dipilih.
5. Isi tugas untuk dua JP, lalu (dari akun admin di perangkat lain) ubah jadwal insidental salah satu JP tersebut → tekan **Perbarui jadwal** → hanya JP yang diubah yang kosong; tugas JP lainnya tetap ada.
6. Kirim pengajuan → status tampil "Menunggu persetujuan".
7. Ganti bahasa ke English dan العربية → label baru ikut berubah.
