# NEO JADWAL V4.1 — EX-RC.3.8.11.1
22 Desember 2026 • Attendance Leave Without JP • TRACE ON

**Status: staging candidate; local release checks passed, production HOLD pending real Supabase staging/UAT.**
Immutable baseline: NEO-JADWAL-V4.1-EX-RC.3.8.11-GITHUB-READY.zip
SHA-256 baseline: 49dd76f7eb2e8ee9c268194625ea1a45ae4d37f0a25ac77190e53d25d96d2d44.

## Implementasi H-46–H-52
| Policy | Implementasi |
| --- | --- |
| H-46 | Tombol kirim tidak lagi memerlukan minimal satu JP jika jadwal efektif telah berhasil diverifikasi dan tidak menampilkan JP. |
| H-47 | Hari tanpa JP termasuk hari libur siswa/weekend dapat diajukan. Kalender tidak otomatis menyimpulkan guru bebas kewajiban hadir. |
| H-48 | Sehari penuh tanpa JP: satu record izin tanggal, 0 JP; penanda attendance_only. |
| H-49 | Sebagian hari tanpa JP: jam mulai dan selesai WIB, format HH:MM; selesai setelah mulai pada tanggal yang sama. |
| H-50 | Tidak membuat kelas/JP/Badal/tugas palsu. Jalur JP lama tetap utuh. |
| H-51 | Hari APPROVED masuk rekap kategori, rekap hari manajemen, profil individu, statistik aktivitas efektif dan log tugas. JP tetap nol. |
| H-52 | Sakit, non-sakit, catatan privat, persetujuan biasa, WhatsApp, admin bypass, Rekam Medis, audit, reminder dan dashboard tetap terhubung. |

## Detail operasional
* Tidak mengubah kalender pendidikan, jadwal ujian, jadwal reguler atau record izin lama. Mode Normal mendapat jalur baru, sedangkan izin ujian tetap berbasis sesi.
* JIka JP efektif tersedia, alur pemilihan JP lama tetap berlaku, termasuk FREE pada hari kerja nominal sesuai kebijakan lama. Tidak ada pembuatan FREE/JP semu tambahan oleh jalur no-JP.
* Backend mengunci per guru/tanggal, menolak duplikasi aktif, payload campuran JP/tugas, waktu tidak valid, dan upaya menghindari jadwal aktif. Jika penugasan nyata muncul antara submit dan approve, approval meminta peninjauan ulang.
* Izin sehari penuh mencatat tanggal; izin sebagian hari juga mencatat rentang WIB. Hari unik adalah hari yang memiliki catatan izin, bukan perhitungan jam kerja yang hilang atau bukti absensi fisik.
* Tidak menafsirkan izin berbasis jam menjadi pola terlambat/pulang cepat JP; pola lama tetap berbasis JP. Persentase JP tidak dinaikkan oleh izin tanpa JP.
* Catatan kesehatan tetap privat; dashboard hanya menyajikan lingkup izin yang approved dan informasi operasional yang sudah diizinkan. Bypass hanya untuk akun staf terverifikasi, status Bypassed mengikuti EX-RC.3.8.11.
* Label tambahan disediakan dalam Bahasa Indonesia seperti formulir kesehatan sebelumnya.

## Deployment (staging)
1. Pastikan baseline EX-RC.3.8.11 dan migration 202612160001 sudah terpasang. Jalankan preflight baca-saja `supabase/verifiers/202612220001_v4_1_exrc38111_attendance_preflight.sql` (semua true sebelum migration).
2. Backup database staging. Jalankan sekali **202612220001_v4_1_exrc38111_attendance_leave.sql** dari folder migrations atau SQL ZIP. DDL berada dalam satu transaksi. Jangan jalankan ulang migration lama.
3. Jalankan verifier baca-saja; semua true, invalid_attendance_children_expected_zero=0.
4. Jalankan smoke rollback hanya di staging; skrip membutuhkan staff aktif dan menyisipkan fixture sementara yang di-rollback. Jangan jalankan di produksi.
5. Upload isi GitHub-ready ZIP ke branch preview/staging private. Atur environment variables Supabase Vercel Preview, build menggunakan npm ci. Jangan upload file .env.local, service role, secret key.
6. UAT melalui HP dan desktop: guru non-sakit 0 JP, sakit 0 JP lengkap, partial jam, admin bypass, duplicate rejection, persetujuan, dashboard, rekap 1 tanggal/0 JP, izin JP reguler dan exam.
7. Setelah UAT dan verifier valid pada Supabase staging, manajemen dapat memutuskan production release. Terapkan SQL terlebih dahulu, lalu deploy frontend.

## Hasil uji dan batasan
* Lockfile baseline yang tidak sinkron sudah diregenerasi melalui npm; npm ci sukses, TypeScript dan Vite build sukses.
* 9 tes baru lulus. Suite seluruh berkas dengan tsx loader: 1.328/1.336 lulus; 8 kegagalan legacy identik dengan baseline 1.319/1.327. Tidak ada tambahan kegagalan terdeteksi. Daftar ada di release/exrc38111/QA-summary.txt.
* 120 migration non-verifier (termasuk patch) berhasil dijalankan pada PostgreSQL lokal via PGlite, menggunakan shim auth/storage minimal khusus uji. Verifier 10/10 true; child count 0; smoke rollback lulus. Ini bukan pengujian Supabase production atau pengujian UI perangkat fisik.
* Belum mengubah repository GitHub, Vercel atau database Supabase live.

## Recovery
Jika frontend bermasalah, kembalikan deployment ke EX-RC.3.8.11. Jangan hapus kolom atau tabel izin/health jika pengajuan tanpa JP telah tercatat. Schema bersifat additive; versi lama tidak menampilkan lingkup jam tanpa JP dengan tepat. Tetapkan prosedur recovery data dengan backup jika ada masalah database.
