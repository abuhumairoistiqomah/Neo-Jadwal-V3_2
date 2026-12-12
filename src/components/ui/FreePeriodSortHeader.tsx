import React from 'react';
import { ArrowDown, ArrowUp, ArrowUpDown } from 'lucide-react';
import type { FreePeriodSort, FreePeriodSortKey } from '../../domain/schedule/freePeriodSort';

export function FreePeriodSortHeader({ sort, sortKey, onSort, children, className = '', id }: {
  sort: FreePeriodSort; sortKey: FreePeriodSortKey; onSort: (key: FreePeriodSortKey) => void;
  // Compatibility with projects lacking React JSX IntrinsicAttributes. React consumes key; do not read or forward it.
  key?: string | number;
  children: React.ReactNode; className?: string; id?: string;
}) {
  const active = sort.key === sortKey;
  const Icon = active ? (sort.direction === 'asc' ? ArrowUp : ArrowDown) : ArrowUpDown;
  return <th id={id} scope="col" aria-sort={active ? (sort.direction === 'asc' ? 'ascending' : 'descending') : 'none'} className={className}>
    <button type="button" onClick={() => onSort(sortKey)} title={sortKey === 'teacher' ? 'Urutkan nama guru' : `Urutkan kelas pada JP ${sortKey}`} className="inline-flex items-center justify-center gap-1.5 rounded-md px-1 py-1 hover:bg-indigo-50 hover:text-indigo-700 focus-visible:outline-2 focus-visible:outline-indigo-500 transition-colors whitespace-nowrap">
      {children}<Icon aria-hidden="true" className={`w-3.5 h-3.5 shrink-0 ${active ? 'text-indigo-600' : 'opacity-40'}`}/>
    </button>
  </th>;
}
