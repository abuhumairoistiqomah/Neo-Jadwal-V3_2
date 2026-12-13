# TRACE V3.20 RC1.7.1 HF10 — Input Massal Aturan Guru Badal, Persentase Mengajar (Free Tugas Sekolah), Sidebar Wrap

## Permintaan
1. Aturan Guru Badal dibagi menjadi sub menu (tab) **Input Individu** dan **Input Massal**; Input Massal memakai ceklist guru.
2. Guru yang sudah punya restriksi bentrok: pilihan **Lewati / Timpa / Batal**.
3. Kebutuhan Badal pada input massal: **satu aturan per guru**.
4. Tombol **Nonaktifkan Semua** untuk satu kelompok input massal.
5. Management Analytics: kolom **Persentase Mengajar (Free Tugas Sekolah)**; izin Tugas Sekolah tidak mengurangi persentase. "Belum Dikategorikan" tetap mengurangi. Kolom tidak mengikuti filter Jenis Izin.
6. Label menu kiri yang panjang turun ke baris berikutnya, tidak lagi terpotong "…".

## Desain

### A. Database (migration `202611280001_v3_20_rc1_7_1_hf10_bulk_substitute_constraints.sql`)
| Objek | Isi |
|---|---|
| `substitute_constraints.batch_id` | uuid nullable + index parsial. Diisi hanya oleh input massal. |
| `ejadwal_substitute_rules_overlap_v1` | Aturan bentrok: rentang JP beririsan **dan** tanggal/hari beririsan (DATE–DATE sama tanggal; DATE–WEEKLY hari ISO sama atau "setiap hari" dan tanggal di dalam masa berlaku; WEEKLY–WEEKLY hari sama/setiap hari dan masa berlaku beririsan). |
| `ejadwal_bulk_save_substitute_constraints_v1(teacher_ids, rule, mode, note)` | Staff-only, satu transaksi. `STRICT` gagal bila ada bentrok baru (pengaman jika data berubah setelah pratinjau); `SKIP` = Lewati; `OVERWRITE` = Timpa (memanggil `ejadwal_change_substitute_constraint_v319(..., 'DEACTIVATE')` sehingga cascade badal tugas resmi + audit sama dengan tombol Nonaktifkan). Validasi identik dengan form individu. Satu audit ringkasan `SUBSTITUTE_CONSTRAINT_BULK_CREATE`. |
| `ejadwal_deactivate_substitute_batch_v1(batch_id, note)` | Nonaktifkan Semua; alasan wajib; memakai jalur nonaktif yang sama per baris. |

Tidak ada snapshot versi jadwal yang dibuat (audit restriksi bukan aksi versioning), jadi tidak menambah beban storage HF8.

### B. Aplikasi
- `src/domain/substituteConstraintBulk.ts`: cermin TypeScript aturan bentrok (untuk pratinjau), validasi draft, filter ceklist (nama, Ikhwan/Akhwat, jenjang dari `levels_text`, rumpun dari `subject_cluster`), ringkasan kelompok.
- `src/components/SubstituteConstraintBulkEditor.tsx`: form aturan sekali isi; ceklist dengan "Pilih semua hasil filter" / "Kosongkan pilihan" dan penanda "SUDAH ADA RESTRIKSI"; dialog konfirmasi. Tanpa bentrok → Simpan/Batal. Ada bentrok → Lewati/Timpa/Batal, lengkap dengan daftar restriksi lama, penanda MINGGUAN, dan jumlah badal tugas resmi yang akan dibatalkan.
- `SubstituteConstraintAdmin.tsx`: tablist Input Individu / Input Massal; panel "Kelompok Input Massal" dengan tombol **Nonaktifkan Semua (n)**; badge **MASSAL** di Daftar Restriksi; klik Edit pada daftar otomatis kembali ke tab Individu.
- `operationalRulesRepository.ts`: `bulkSaveSubstituteConstraints`, `deactivateSubstituteBatch`, pesan galat berbahasa Indonesia, kolom guru tambahan untuk filter.

### C. Management Analytics
- Rumus: JP Mengajar Efektif ÷ (JP Mengajar Efektif + (JP ALL − JP SCHOOL_DUTY)) × 100%.
- Sah karena RPC kategori V3.20 RC1.2 memberi tepat satu kategori per guru/tanggal/JP (`DISTINCT ON` dengan prioritas) dan `ALL` adalah total kunci yang sama, sehingga ALL − SCHOOL_DUTY = Urusan Pribadi + Belum Dikategorikan, tanpa hitung ganda.
- Dihitung dari data yang sudah dimuat; **tanpa migration dan tanpa RPC baru**. Tidak mengikuti filter Jenis Izin. Penyebut 0 → "—" (bukan 0%).
- Bisa diurutkan, ikut CSV (kolom terakhir).

### D. Sidebar
Label menu desktop dan HP memakai `whitespace-normal break-words`; ikon sejajar baris pertama. Sidebar ringkas (ikon saja) tidak berubah.

## Pengujian di lingkungan pembuat paket
- Migration HF10 dijalankan dua kali pada Postgres 16 lokal berisi seluruh migration E-Jadwal (idempoten).
- Skenario SQL: tamu ditolak (`STAFF_REQUIRED`); STRICT dengan bentrok gagal tanpa menyimpan apa pun; SKIP membuat hanya guru tak bentrok; OVERWRITE menonaktifkan aturan lama (termasuk mingguan) dan membatalkan badal OFFICIAL_DUTY-nya (`coverage_hidden` = 1); validasi JP/alasan/guru; Nonaktifkan Semua wajib alasan dan hanya menyentuh kelompoknya; matriks bentrok DATE/WEEKLY.
- `npm test` (Node 22 strip-types): hasil identik dengan HF9.1 + 10/10 tes HF10. Empat file yang gagal di lingkungan ini juga gagal di HF9.1 (dua butuh paket npm, dua memang gagal sebelumnya).
- Type-check strict file domain baru: lolos.
- HF10.1: `SubstituteConstraintBulkEditor.tsx` dan `substituteConstraintBulk.ts` memakai `Array.from(new Set<string>(...))` agar `npm run lint` tidak menebak tipe `unknown` (TS2339 pada `localeCompare`).

## Perubahan tes lama
- `v3-18-analytics-history.test.ts`: jumlah kolom CSV 7 → 8 dan memastikan kolom baru ada.
