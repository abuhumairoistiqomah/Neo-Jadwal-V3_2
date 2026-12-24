import React from "react";

/** Grey lesson shapes while real data loads. The words stay available to screen readers. */
export function LessonSkeleton({ label }: { label: string }) {
  return <div role="status" className="neo-skeleton">
    <span className="sr-only">{label}</span>
    <i className="neo-skeleton-card" />
    {[1, 2, 3, 4].map(row => <i key={row} />)}
  </div>;
}
