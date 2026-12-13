# E-JADWAL V3.20 RC1.7.1 HF7.7 — Management Analytics: Teaching % Excluding School Duty

**Baseline:** RC1.7.1 HF7.6. **Release status:** source patch, local domain test passed; deploy/build validation still required in the target environment.

## What changed

Management Analytics → Beban Operasional Guru now includes a sortable **Persentase JP Mengajar (Non Tugas Sekolah)** column, next to the existing teaching percentage. The extra metric also appears in the existing CSV export. Previous columns, category-based JP counts, and filtering behavior are preserved.

Formula (across the selected date range):

```
E = JP Mengajar Efektif (V3.18)
P = JP tidak mengajar kategori PERSONAL (V3.20)
U = JP tidak mengajar kategori UNCLASSIFIED (V3.20)
D = JP tidak mengajar kategori SCHOOL_DUTY (V3.20)

non-school-duty teaching % = 100 × E / (E + P + U), when E+P+U > 0
  if E+P+U = 0 and D > 0: 100% (administrative policy)
  if E+P+U = 0 and D = 0: — (no JP recorded)
```

School duty is ignored rather than counted as classroom instruction. Thus a teacher with only school-duty absence scores 100% by policy; it does *not* certify physical teaching presence. A mixture of 20 effective JP, 5 personal leave JP and 7 school-duty JP scores 80.0%. UNCLASSIFIED absences stay chargeable rather than being silently excused.

The metric is calculated from all category rows regardless of the active Jenis Izin dropdown. Per-slot de-duplication and source priority continue to be supplied by the existing `ejadwal_leave_category_teacher_activity_v320` RPC. The current date filter, search and CSV export remain supported. No added API calls, Supabase database changes, migrations or extra snapshots are required.

## Files changed

- `src/domain/managementAnalytics.ts`: calculated metric, sort key and CSV field.
- `src/components/ManagementAnalytics.tsx`: header, cell, description and table colspan.
- `src/__tests__/v3-20-rc1-2-management-category-fix.test.ts`: school-only, mixed-category, unclassified, empty data, sorting, category independence and CSV tests.
- `src/__tests__/v3-18-analytics-history.test.ts`: update CSV contract to eight columns.

## Verification

- `node --experimental-strip-types --test src/__tests__/v3-20-rc1-2-management-category-fix.test.ts`: **5 / 5 passed** on the packaging environment.
- TypeScript/TSX syntax transpilation: **passed** for the modified source/test files.
- Full `npm run lint`, `npm test` and `npm run build` **not run** here because project dependencies are not installed and offline package retrieval was unavailable. Run them after `npm ci` in a connected local/CI environment and verify in staging before production deployment.

## Deploy

- **No SQL migration.** Apply the PATCH over the matching HF7.6 source, or use the new full package.
- PERSONAL retains the source's `.env.local` unmodified; SHAREABLE and PATCH do not contain `.env.local`.
- Rebuild and deploy frontend; refresh Management Analytics and validate example teachers, category dropdown and CSV.
