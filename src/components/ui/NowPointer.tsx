import React, { useEffect, useState } from "react";
import { isClockNow, schoolClockMinutes } from "../../domain/schedule/workspaceOverview";
import { useLanguage } from "../../i18n/LanguageProvider";

/** Red pointer beside the lesson whose time is now (WIB). Render it only for today's active lessons. */
export function NowPointer({ time }: { time?: string }) {
  const { t } = useLanguage();
  const [minutes, setMinutes] = useState(() => schoolClockMinutes());
  useEffect(() => {
    const update = () => { if (!document.hidden) setMinutes(schoolClockMinutes()); };
    const timer = window.setInterval(update, 15_000);
    document.addEventListener("visibilitychange", update);
    return () => { window.clearInterval(timer); document.removeEventListener("visibilitychange", update); };
  }, []);
  if (!isClockNow(time, minutes)) return null;
  return <svg className="neo-now-pointer" viewBox="0 0 40 44" role="img" aria-label={t("Sekarang")}>
    <title>{t("Sekarang")}</title>
    <path d="M6 22 34 6V38Z" />
  </svg>;
}
