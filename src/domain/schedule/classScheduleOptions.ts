/** Prioritise visible remedial classes without changing ordinary class order. */
export function orderClassScheduleOptions(regular: readonly string[], visibleTemporary: readonly string[]): string[] {
  const all = [...new Set([...regular, ...visibleTemporary])].sort();
  const remedial = new Set(visibleTemporary.filter(name => /^REMEDIAL(?:\s|$)/i.test(name)));
  const day = (name: string) => {
    // Accept legacy numbered labels until the database rename is applied.
    const match = name.match(/\s(?:DAY\s+)?(\d+)\s+(?:IKHWAN|AKHWAT)$/i);
    return match ? Number(match[1]) : Number.MAX_SAFE_INTEGER;
  };
  const priority = all.filter(name => remedial.has(name));
  // Stable sort preserves the previous alphabetical order within each day.
  priority.sort((a, b) => day(a) - day(b));
  return [...priority, ...all.filter(name => !remedial.has(name))];
}
