import type { ActivePage } from './models';

export const PREVIEW_MODE_PARAM = 'neo-view';
export const PREVIEW_PAGE_PARAM = 'neo-page';
export const PREVIEW_MESSAGE = 'neo-jadwal-preview-v4';
export const PREVIEW_RELOAD_WARNING = 'Beralih tampilan akan memuat ulang halaman. Pastikan perubahan sudah disimpan. Lanjutkan?';
export const PREVIEW_WIDTHS = [360, 390, 430] as const;
export type PreviewMode = 'mobile' | 'frame' | 'desktop';

// Presentation/navigation only. Existing App role checks and database RLS remain authoritative.
const pages: readonly ActivePage[] = [
  'dashboard','ajukan-izin','lengkapi-tugas','approval-izin','approved-leave-list','action-center',
  'management-analytics','medical-records','teacher-statistics','jadwal-lengkap','jadwal-kelas','jadwal-ruangan',
  'guru-pengampu-kelas','list-mapel','jam-kosong-individu','jam-kosong-semua','tabel-jam-kosong',
  'input-pengganti','log-pengganti','statistik','rekap-guru','master-data','schedule-import','schedule-dated-import','temporary-classes',
  'schedule-syaikh-import','schedule-incidental','substitute-constraints','academic-calendar',
  'operational-calendar','education-calendar','education-calendar-admin','schedule-control-center','exam-periods','exam-import','exam-dashboard','exam-supervisor-broadcast','exam-personal','exam-class','exam-room','exam-leave','exam-leave-approval','exam-badal','exam-availability','exam-log','exam-analytics','exam-committee','exam-controlling',
];
export function parsePreviewPage(value: unknown): ActivePage {
  return typeof value === 'string' && pages.includes(value as ActivePage) ? value as ActivePage : 'dashboard';
}
export function previewMode(search: string, embedded: boolean): PreviewMode {
  const mode = new URLSearchParams(search).get(PREVIEW_MODE_PARAM);
  if (mode === 'mobile' && !embedded) return 'mobile';
  if (mode === 'frame' && embedded) return 'frame';
  return 'desktop';
}
export function previewPage(search: string): ActivePage {
  return parsePreviewPage(new URLSearchParams(search).get(PREVIEW_PAGE_PARAM));
}
/** Never forward auth callbacks, other query flags or URL fragments to the frame. */
export function previewUrl(href: string, mode: PreviewMode, page: ActivePage): string {
  const url = new URL(href);
  url.search = '';
  url.hash = '';
  if (mode !== 'desktop') url.searchParams.set(PREVIEW_MODE_PARAM, mode);
  url.searchParams.set(PREVIEW_PAGE_PARAM, parsePreviewPage(page));
  return url.toString();
}
