import React from "react";

/** "07:40 - 08:40" as one line on computers; phones stack start and end in a narrow column. */
export function LessonClock({ time, className = "" }: { time?: string; className?: string }) {
  const [start, end] = (time || "").split(" - ");
  return <span className={`neo-lesson-clock ${className}`}><b>{start}</b>{end && <><i> - </i><span>{end}</span></>}</span>;
}
