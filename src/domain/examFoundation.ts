export interface ExamEventDraft { id?: string; title: string; date_start: string; date_end: string; updated_at?: string }
export interface ExamEvent extends ExamEventDraft { id: string; status: 'DRAFT' | 'PUBLISHED' | 'FINALIZED'; updated_at: string }
export function validExamDate(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value) || value.startsWith('0000')) return false;
  const date = new Date(`${value}T00:00:00Z`);
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0,10) === value;
}
export function examDraftValid(input: ExamEventDraft): boolean {
  return input.title.trim().length > 0 && input.title.trim().length <= 160 && validExamDate(input.date_start) && validExamDate(input.date_end) && input.date_start <= input.date_end && (!input.id || Boolean(input.updated_at));
}
// Foundation only: no automatic context switch is wired until published schedules exist.
export function isPublishedExamDate(event: ExamEvent, date: string): boolean {
  return event.status === 'PUBLISHED' && validExamDate(date) && event.date_start <= date && date <= event.date_end;
}
