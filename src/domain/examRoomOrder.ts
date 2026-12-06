/** Display order only: preserve the actual room codes used by RPCs and imports. */
const naturalRoomCollator = new Intl.Collator('en', {numeric: true, sensitivity: 'base'});
export function compareExamRoomCodes(a: string, b: string): number {
 return naturalRoomCollator.compare(a,b) || (a < b ? -1 : a > b ? 1 : 0);
}
export function sortExamRoomCodes(rooms: readonly string[]): string[] {
 return [...rooms].sort(compareExamRoomCodes);
}
