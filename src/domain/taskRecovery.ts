export interface StoredTaskAccess {
  requestCode: string;
  teacherName: string;
  scheduleDate: string;
  uploadToken: string;
  expiresAt: string;
}

const STORAGE_KEY = "ejadwal_task_access_v1";

function normalize(value: unknown): string {
  return String(value ?? "").trim().toLocaleLowerCase("id-ID");
}

export function readStoredTaskAccess(): StoredTaskAccess[] {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed.filter((item) => item && item.requestCode && item.uploadToken) : [];
  } catch {
    return [];
  }
}

export function saveStoredTaskAccess(access: StoredTaskAccess): void {
  const current = readStoredTaskAccess().filter((item) => item.requestCode !== access.requestCode);
  current.unshift(access);
  localStorage.setItem(STORAGE_KEY, JSON.stringify(current.slice(0, 40)));
}

export function findStoredTaskAccess(teacherName: string, scheduleDate: string): StoredTaskAccess | null {
  const teacherKey = normalize(teacherName);
  return readStoredTaskAccess().find((item) => (
    normalize(item.teacherName) === teacherKey
    && item.scheduleDate === scheduleDate
    && Boolean(item.uploadToken)
    && (!item.expiresAt || new Date(item.expiresAt).getTime() > Date.now())
  )) || null;
}

/** Teacher-facing task recovery is organized by calendar date, not by JP. */
export interface DatedPendingTask {
  key: string;
  tanggal: string;
  jam_ke: number;
}

export function groupPendingTasksByDay<T extends DatedPendingTask>(sessions: T[]): Array<{ date: string; sessions: T[] }> {
  const groups = new Map<string, T[]>();
  for (const session of sessions) {
    const group = groups.get(session.tanggal) || [];
    group.push(session);
    groups.set(session.tanggal, group);
  }
  return [...groups.entries()]
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([date, rows]) => ({ date, sessions: rows.sort((a, b) => a.jam_ke - b.jam_ke) }));
}

export function nextPendingTaskOnSameDay<T extends DatedPendingTask>(sessions: T[], completed: T): T | null {
  return sessions.find((session) => session.tanggal === completed.tanggal && session.key !== completed.key) || null;
}
