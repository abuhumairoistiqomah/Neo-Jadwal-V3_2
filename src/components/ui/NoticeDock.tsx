import React, { useEffect, useRef } from "react";
import { X, type LucideIcon } from "lucide-react";
import { useLanguage } from "../../i18n/LanguageProvider";

export interface NoticeItem {
  id: string;
  label: string;
  icon: LucideIcon;
  /** null: could not be loaded, so never show it as "nothing". */
  count: number | null;
  /** Looking ahead, not about today: blue instead of red. */
  calm?: boolean;
  content: React.ReactNode;
}

/** Computer Dashboard: one icon per notice with its number, details in a pop-up. */
export function NoticeDock({ items, open, onOpen }: { items: NoticeItem[]; open: string; onOpen: (id: string) => void }) {
  const { t } = useLanguage();
  const root = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) return;
    const outside = (event: MouseEvent) => { if (!root.current?.contains(event.target as Node)) onOpen(""); };
    const escape = (event: KeyboardEvent) => { if (event.key === "Escape") onOpen(""); };
    document.addEventListener("mousedown", outside);
    document.addEventListener("keydown", escape);
    return () => { document.removeEventListener("mousedown", outside); document.removeEventListener("keydown", escape); };
  }, [open, onOpen]);
  const active = items.find(item => item.id === open);
  return <div className="neo-dock" ref={root}>
    {items.map(({ id, label, icon: Icon, count, calm }) => <button key={id} type="button" id={`notice-${id}`}
      title={t(label)} aria-label={`${t(label)}: ${count ?? "!"}`} aria-expanded={open === id}
      data-empty={count === 0 || undefined} onClick={() => onOpen(open === id ? "" : id)}>
      <Icon className="w-5 h-5" aria-hidden="true" />
      {count !== 0 && <b className={calm ? "neo-dock-calm" : ""} aria-hidden="true">{count === null ? "!" : count > 99 ? "99+" : count}</b>}
    </button>)}
    {active && <div className="neo-dock-popup" role="dialog" aria-label={t(active.label)}>
      <div className="neo-dock-title"><h3>{t(active.label)}</h3>
        <button type="button" onClick={() => onOpen("")} aria-label={t("Tutup")}><X className="w-4 h-4" aria-hidden="true" /></button></div>
      {active.content}
    </div>}
  </div>;
}
