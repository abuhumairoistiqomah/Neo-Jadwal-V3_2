# E-JADWAL V3.20 RC1.7.1 HF7.5 — Dashboard Class Clock Accuracy

## Baseline
RC1.7.1 HF7.4. No database migration. No changes to schedules, permissions, tasks or Supabase.

## Akar masalah
Pada `Dashboard.tsx`, label waktu Jadwal Harian Kelas sebelumnya mencari jam lewat `schedules.find` menurut hari, JP dan kategori tingkat 1–2, **tanpa memastikan kelas yang sedang dibuka**. Baris dari kelas lain (misalnya akhwat) dapat terpilih untuk kelas ikhwan, begitu juga jadwal kelas 3+ saat Jumat.

## Perbaikan
- Memindahkan resolusi jam ke helper murni `src/domain/schedule/dashboardClassTime.ts`.
- Prioritas: jadwal insidental efektif khusus tanggal **untuk kelas persis** → jadwal efektif kelas persis → master untuk kelas+hari+JP yang sama.
- Pertahankan pengecualian JP6 Senin–Kamis: tingkat 1–2 selesai 14.20, kelas lain 15.00, kecuali jam insidental khusus yang valid.
- Jumat JP3 mengambil nilai `end_time` aktual milik kelas: kelas 1–2 dapat tetap 10.20; kelas 3 ke atas 10.30 **apabila master Supabase sudah diperbaiki**.
- Jika sebuah slot tidak memiliki jam khusus kelas yang tersimpan, tampilkan `—` daripada meminjam konstanta waktu generik yang bisa salah.
- Tambah tes regresi HF7.5 ke `npm test` dan `npm run test:320`.

## File berubah (dibanding HF7.4)
1. `src/components/Dashboard.tsx`
2. `src/domain/schedule/dashboardClassTime.ts` (baru)
3. `src/__tests__/v3-20-rc1-7-1-hf7-5-dashboard-class-time.test.ts` (baru)
4. `package.json`
5. `RC1_7_1_HF7_5_RELEASE_NOTES.md` (baru)

## Pemeriksaan lingkungan pembuat paket
- 8/8 tes regresi HF7.5 lolos menggunakan transpilation test harness (standalone).
- Typecheck terisolasi `dashboardClassTime.ts` lolos melalui `tsc --noEmit` global.
- Full `npm ci`/`npm run lint`/`npm run build` **belum** bisa diverifikasi karena registry npm tidak dapat dijangkau dalam lingkungan pembuat paket.

## UAT setelah instalasi (staging)
1. Bukalah `Dashboard` → Jadwal Harian Kelas → `01 INTER 1 I`, Senin–Kamis JP2: harus 08:40–09:40 bila DB kelas itu demikian.
2. Buka kelas akhwat dengan jam JP2 09:00–10:00: tidak boleh berubah mengikuti jam ikhwan.
3. Jumat JP3: kelas 1–2 berakhir 10:20 dan kelas 3+ berakhir 10:30 **jika masing-masing row Supabase mencatat begitu**.
4. Pastikan perubahan jam insidental yang eksplisit tetap diprioritaskan.
5. Pastikan JP6 Senin–Kamis kelas 1–2 tetap 14:20.
6. Jalankan `npm.cmd run lint`, `npm.cmd test`, `npm.cmd run test:320`, dan `npm.cmd run build` di mesin pengguna sebelum deploy.

## Instalasi
Jika berada di HF7.4, ekstrak PATCH dari root proyek (sejajar `package.json`), lalu jalankan pemeriksaan. Tidak perlu SQL.

**Paket PERSONAL mengandung `.env.local` asli. JANGAN dibagikan ke pihak lain atau di-commit ke GitHub.**
