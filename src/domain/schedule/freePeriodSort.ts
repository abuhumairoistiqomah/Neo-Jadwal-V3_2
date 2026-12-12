/** Presentation-only ordering shared by the normal and effective free-period tables. */
export type FreePeriodSortKey = 'teacher' | number;
export type FreePeriodSort = { key: FreePeriodSortKey; direction: 'asc' | 'desc' };
export const defaultFreePeriodSort: FreePeriodSort = { key: 'teacher', direction: 'asc' };
const collator = new Intl.Collator('id', { numeric: true, sensitivity: 'base' });
export function toggleFreePeriodSort(current: FreePeriodSort, key: FreePeriodSortKey): FreePeriodSort {
  return { key, direction: current.key === key && current.direction === 'asc' ? 'desc' : 'asc' };
}
export function sortedClassNames(classes: readonly string[]): string[] {
  return [...new Set(classes.map(c => c.trim()).filter(Boolean))].sort(collator.compare);
}
export function sortFreePeriodTeachers<T extends { nama: string }>(teachers: readonly T[], sort: FreePeriodSort, classesFor: (teacher: T, jp: number) => readonly string[]): T[] {
  const direction = sort.direction === 'asc' ? 1 : -1;
  const key = sort.key;
  const decorated = teachers.map(teacher => ({ teacher, classes: key === 'teacher' ? [] : sortedClassNames(classesFor(teacher, key)) }));
  return decorated.sort((a,b) => {
    const byName = collator.compare(a.teacher.nama, b.teacher.nama);
    if (key === 'teacher') return direction * byName;
    // Unassigned/closed/leave-only cells stay at the bottom in either direction.
    if (!a.classes.length || !b.classes.length) return a.classes.length ? -1 : b.classes.length ? 1 : byName;
    for (let i = 0; i < Math.min(a.classes.length,b.classes.length); i++) {
      const cmp = collator.compare(a.classes[i],b.classes[i]);
      if (cmp) return direction * cmp;
    }
    return direction * (a.classes.length - b.classes.length) || byName;
  }).map(x => x.teacher);
}
