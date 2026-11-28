# E-JADWAL V3.20 RC1.7.1 HF10 — Input Massal Restriksi, Persentase Mengajar (Free Tugas Sekolah), Sidebar Wrap

## Baseline
RC1.7.1 HF9.1 (sudah termasuk migration HF8).

## Wajib sebelum memakai Input Massal
Jalankan di Supabase SQL Editor (staging dulu):
`supabase/migrations/202611280001_v3_20_rc1_7_1_hf10_bulk_substitute_constraints.sql`

Migration ini **tidak menghapus data**. Isinya: satu kolom `batch_id`, tiga fungsi. Aman dijalankan ulang.
Kolom Management Analytics dan sidebar **tidak** membutuhkan migration.

## Fitur baru
1. **Aturan Guru Badal → tab Input Individu / Input Massal.**
   - Input Massal: aturan diisi sekali, centang banyak guru (cari nama, filter Ikhwan/Akhwat, Jenjang, Rumpun, "Pilih semua hasil filter").
   - Guru yang sudah punya restriksi bentrok ditandai. Saat menyimpan: **Lewati** / **Timpa** / **Batal**.
   - Timpa menonaktifkan restriksi lama (bisa diaktifkan lagi) dan membatalkan badal tugas resmi dari restriksi lama tersebut. Semua terjadi dalam satu transaksi.
   - Setiap guru tetap menjadi satu aturan sendiri; Kebutuhan Badal ditentukan per guru seperti biasa.
   - Panel **Kelompok Input Massal** dengan tombol **Nonaktifkan Semua**; restriksi hasil input massal diberi badge **MASSAL**.
2. **Management Analytics → kolom Persentase Mengajar (Free Tugas Sekolah).**
   - = JP Mengajar Efektif ÷ (JP Mengajar Efektif + JP tidak mengajar selain Tugas Sekolah) × 100%.
   - Izin Tugas Sekolah tidak mengurangi; Urusan Pribadi dan Belum Dikategorikan tetap mengurangi.
   - Tidak mengikuti filter Jenis Izin. Bisa diurutkan dan ikut CSV.
3. **Sidebar**: label menu yang panjang turun ke baris berikutnya, tidak lagi terpotong "…".

## File berubah (dibanding HF9.1)
1. `supabase/migrations/202611280001_v3_20_rc1_7_1_hf10_bulk_substitute_constraints.sql` (baru)
2. `src/domain/substituteConstraintBulk.ts` (baru)
3. `src/components/SubstituteConstraintBulkEditor.tsx` (baru)
4. `src/components/SubstituteConstraintAdmin.tsx`
5. `src/infrastructure/repositories/operationalRulesRepository.ts`
6. `src/domain/managementAnalytics.ts`
7. `src/components/ManagementAnalytics.tsx`
8. `src/App.tsx`
9. `src/__tests__/v3-20-rc1-7-1-hf10-bulk-restriction-analytics.test.ts` (baru)
10. `src/__tests__/v3-18-analytics-history.test.ts` (jumlah kolom CSV 7 → 8)
11. `package.json` (tes HF10 masuk `npm test` dan `npm run test:320`)
12. `TRACE_V3_20_RC1_7_1_HF10_BULK_RESTRICTION_ANALYTICS.md`, `RC1_7_1_HF10_RELEASE_NOTES.md` (baru)

## Release gate (di komputer/staging)
1. Ekstrak ke **folder baru** (jangan timpa folder lama).
2. `npm ci` → `npm run lint` → `npm test` → `npm run build`.
3. Jalankan migration HF10 di Supabase staging.

## UAT
1. Aturan Guru Badal → tab **Input Massal** → Tanggal Tertentu, JP0–6, HARD BLOCK, alasan "Uji Massal" → filter Ikhwan → Pilih semua hasil filter → **Periksa & Simpan** → Simpan. Daftar restriksi menampilkan badge MASSAL; panel Kelompok Input Massal muncul.
2. Ulangi dengan tanggal yang sama untuk beberapa guru yang sama → dialog bentrok muncul.
   - **Batal** → tidak ada yang berubah, centang tetap.
   - **Lewati** → hanya guru tak bentrok yang dibuat.
   - **Timpa** → restriksi lama menjadi NONAKTIF, yang baru aktif.
3. Panel Kelompok Input Massal → **Nonaktifkan Semua** → isi alasan → semua restriksi kelompok itu menjadi NONAKTIF.
4. Klik **Edit** pada restriksi mana pun → otomatis pindah ke tab Input Individu.
5. Management Analytics → kolom **Persentase Mengajar (Free Tugas Sekolah)**: guru yang izinnya hanya Tugas Sekolah tampil 100%. Ganti filter Jenis Izin → kolom ini tidak berubah. Unduh CSV → kolom terakhir ada.
6. Sidebar → "Kalender Operasional KBM", "Versi & Konflik Jadwal", "Input Kalender Pendidikan" tampil utuh dua baris.
