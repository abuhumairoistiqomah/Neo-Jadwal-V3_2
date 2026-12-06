import { useEffect, useRef, useState } from 'react';
import { Monitor, Smartphone } from 'lucide-react';
import { useLanguage } from '../../i18n/LanguageProvider';
import { isLocale, LOCALE_STORAGE_KEY } from '../../i18n/translations';
import { parsePreviewPage, previewPage, previewUrl, PREVIEW_MESSAGE, PREVIEW_WIDTHS, PREVIEW_RELOAD_WARNING } from '../../domain/mobilePreview';
import type { ActivePage } from '../../types';

/** Outer chrome only. App and Supabase client are loaded solely in the iframe. */
export function MobilePreview() {
  const { t, setLanguage } = useLanguage();
  const initialPage = useRef(previewPage(window.location.search));
  const activePage = useRef<ActivePage>(initialPage.current);
  const frame = useRef<HTMLIFrameElement>(null);
  const [width, setWidth] = useState<number>(390);
  const [frameWidth, setFrameWidth] = useState(390);
  // Stable src while resizing and while the child navigates its internal pages.
  const [src] = useState(() => previewUrl(window.location.href, 'frame', initialPage.current));
  const exit = () => {
    if (!window.confirm(t(PREVIEW_RELOAD_WARNING))) return;
    window.location.replace(previewUrl(window.location.href, 'desktop', activePage.current));
  };
  useEffect(() => {
    const onMessage = (event: MessageEvent) => {
      if (event.origin !== window.location.origin || event.source !== frame.current?.contentWindow) return;
      if (!event.data || event.data.type !== PREVIEW_MESSAGE) return;
      if (event.data.action === 'page') {
        activePage.current = parsePreviewPage(event.data.page);
        window.history.replaceState(null, '', previewUrl(window.location.href, 'mobile', activePage.current));
      } else if (event.data.action === 'exit') {
        activePage.current = parsePreviewPage(event.data.page);
        exit();
      }
    };
    window.addEventListener('message', onMessage);
    return () => window.removeEventListener('message', onMessage);
    // activePage is a ref. Locale changes can rebind the listener without reloading the frame.
  }, [t]);
  useEffect(() => {
    const syncLocale = (event: StorageEvent) => {
      if (event.key === LOCALE_STORAGE_KEY && isLocale(event.newValue)) setLanguage(event.newValue);
    };
    window.addEventListener('storage', syncLocale);
    return () => window.removeEventListener('storage', syncLocale);
  }, [setLanguage]);
  useEffect(() => {
    const el = frame.current;
    if (!el) return;
    const update = () => setFrameWidth(el.clientWidth);
    update();
    const observer = new ResizeObserver(update);
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  return <div className="neo-preview-shell">
    <header className="neo-preview-toolbar">
      <div className="neo-preview-brand"><Smartphone size={20} aria-hidden="true"/><div><strong>NEO JADWAL V4 · {t('Pratinjau Mobile')}</strong><p>{t('Data langsung · bukan lingkungan simulasi')}</p></div></div>
      <div className="neo-preview-controls">
        <div className="neo-preview-widths" role="group" aria-label={t('Lebar layar')}>
          {PREVIEW_WIDTHS.map(value=><button key={value} type="button" aria-pressed={width===value} onClick={()=>setWidth(value)}>{value} px</button>)}
        </div>
        <button type="button" className="neo-preview-exit" onClick={exit}><Monitor size={17} aria-hidden="true"/>{t('Kembali ke Desktop')}</button>
      </div>
    </header>
    <main className="neo-preview-stage">
      <p className="neo-preview-size" aria-live="polite">{frameWidth} px · {t('Lebar viewport aktual')}</p>
      <iframe ref={frame} title={t('Pratinjau Mobile')} className="neo-preview-frame" src={src} style={{width}} />
    </main>
  </div>;
}
