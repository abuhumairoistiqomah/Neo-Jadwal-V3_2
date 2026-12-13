import React, { useEffect, useLayoutEffect, useId, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { Info } from 'lucide-react';
import { useLanguage } from '../../i18n/LanguageProvider';

/** Hover or keyboard focus reveals help; click/tap pins it. Portal escapes clipped tables.
 * In printed individual reports the original explanation remains visible. */
export function InfoHint({ children, label = 'Informasi teknis' }: { children: React.ReactNode; label?: string }) {
  const id = useId();
  const { t } = useLanguage();
  const trigger = useRef<HTMLButtonElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const leaveTimer = useRef<number | undefined>(undefined);
  const cancelLeave = () => { if (leaveTimer.current !== undefined) window.clearTimeout(leaveTimer.current); leaveTimer.current = undefined; };
  const scheduleLeave = () => { cancelLeave(); leaveTimer.current = window.setTimeout(() => setHovered(false), 160); };
  useEffect(() => () => { if (leaveTimer.current !== undefined) window.clearTimeout(leaveTimer.current); }, []);
  const [hovered, setHovered] = useState(false);
  const [focused, setFocused] = useState(false);
  const [pinned, setPinned] = useState(false);
  const [dismissed, setDismissed] = useState(false);
  const [position, setPosition] = useState({ left: 8, top: 8, width: 320, maxHeight: 240 });
  const open = !dismissed && (hovered || focused || pinned);
  useLayoutEffect(() => {
    if (!open) return;
    const place = () => {
      const box = trigger.current?.getBoundingClientRect();
      if (!box) return;
      const width = Math.max(0, Math.min(360, window.innerWidth - 16));
      const below = window.innerHeight - box.bottom - 12;
      const above = box.top - 12;
      const preferBelow = below >= 180 || below >= above;
      const maxHeight = Math.max(48, Math.min(300, preferBelow ? below : above));
      const height = Math.min(panel.current?.scrollHeight || 120, maxHeight);
      setPosition({ width, maxHeight, left: Math.max(8, Math.min(box.left, window.innerWidth - width - 8)), top: preferBelow ? box.bottom + 6 : Math.max(8, box.top - 6 - height) });
    };
    const dismiss = () => { setPinned(false); setDismissed(true); };
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') dismiss(); };
    const onPointer = (e: PointerEvent) => { const node = e.target as Node; if (!trigger.current?.contains(node) && !panel.current?.contains(node)) dismiss(); };
    place();
    window.addEventListener('resize', place);
    window.addEventListener('scroll', place, true);
    document.addEventListener('keydown', onKey);
    document.addEventListener('pointerdown', onPointer);
    return () => { window.removeEventListener('resize', place); window.removeEventListener('scroll', place, true); document.removeEventListener('keydown', onKey); document.removeEventListener('pointerdown', onPointer); };
  }, [open]);
  return <>
    <button type="button" ref={trigger} className="neo-info-trigger no-print" aria-label={t(label)} aria-expanded={open} aria-describedby={open ? id : undefined}
      onPointerEnter={e => { if (e.pointerType !== 'touch') { cancelLeave(); setDismissed(false); setHovered(true); } }}
      onPointerLeave={scheduleLeave} onFocus={() => {setDismissed(false);setFocused(true);}} onBlur={() => setFocused(false)}
      onClick={() => {setDismissed(pinned);setPinned(!pinned);}}><Info aria-hidden="true" size={17}/></button>
    {open && typeof document !== 'undefined' && createPortal(<div ref={panel} id={id} role="tooltip" onPointerEnter={cancelLeave} onPointerLeave={scheduleLeave} className="neo-info-popover no-print" style={position}>{children}</div>, document.body)}
    <span className="neo-info-print">{children}</span>
  </>;
}
