# TRACE V3.20 RC1.7.1 HF9 — User-Friendly Quick Wins

## Asal temuan
Simulasi pemakaian dari sudut pandang guru dan Wakakur (28 Nov 2026):
- Tamu melihat ±34 menu; 21 di antaranya menu admin bertanda "Lock".
- Teks pengembang tampil di layar (label versi, "Refresh Supabase", "Shadow preview").
- Istilah Badal / Inval / Guru Pengganti dipakai bergantian.
- Status SUBMITTED/APPROVED tampil apa adanya ke guru.
- Nama guru di form izin hanya bisa dipilih dari dropdown panjang.
- Perubahan jadwal saat mengisi form menghapus seluruh pilihan JP dan teks tugas.

## Keputusan desain
| Topik | Keputusan | Alasan |
|---|---|---|
| Menu admin untuk tamu | `if (!showItem) return null;` di peta menu desktop dan HP | Section header menempel di item pertama tiap grup, sehingga judul grup admin ikut hilang tanpa logika tambahan. Route ID tidak berubah. |
| Pintu login | Saklar sidebar tetap; footer "Rute Login" dihapus; deteksi URL `/admin` tetap | Satu pintu yang jelas, tanpa memutus bookmark lama. |
| Keamanan | Tidak berubah | Hak akses tetap ditegakkan RPC/RLS Supabase (ADMIN/WAKASEK). Menyembunyikan menu hanya tampilan. |
| Status | Helper `leaveStatusLabel` lokal di `LeaveRequestForm.tsx` | Hanya label tampilan; nilai DB dan logika `=== 'APPROVED'` tidak disentuh. |
| Istilah | Hanya label menu + judul halaman yang diganti | Teks lain dan nama internal (`input-pengganti`, `InputGuruPengganti`) dipertahankan agar route, tes, dan histori tetap stabil. |
| Perubahan jadwal di form izin | Fingerprint per slot (`Map<slotKey, {period, sig}>`) | Hanya slot yang berubah/hilang yang dibuang pilihannya, dan hanya JP-nya yang dikosongkan tugas/filenya. Pengaman RC4.4.3 (tidak membawa tugas ke kelas/mapel lain) tetap terjaga. Ganti guru/tanggal tetap mereset semuanya. |
| Pencarian nama | Pakai `components/ui/SearchableSelect` yang sudah ada | Konsisten dengan editor admin (RC3.4.3); tidak menambah dependensi. |

## Tidak termasuk HF9 (rencana berikutnya)
- Menggabungkan menu (Izin & Badal Hari Ini, Kalender, Laporan) dan memensiunkan "Statistik Badal (Legacy)".
- Izin rentang tanggal.
- Kirim WA massal untuk badal.
- Login ringan guru dan persetujuan di dalam aplikasi.

## Release gate
1. `npm ci`
2. `npm run lint`
3. `npm test` (termasuk `v3-20-rc1-7-1-hf9-user-friendly.test.ts`)
4. `npm run build`
5. UAT pada `RC1_7_1_HF9_RELEASE_NOTES.md`
