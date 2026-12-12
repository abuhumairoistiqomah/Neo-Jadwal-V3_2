import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { orderClassScheduleOptions } from '../domain/schedule/classScheduleOptions';
import { buildRoomWeekDays } from '../domain/roomWeek';
const regular = ['12 MQ AKHWAT','01 INTER 1 I','02 INTER 1 A'];
const day1 = ['REMEDIAL SD DAY 1 AKHWAT','REMEDIAL SD DAY 1 IKHWAN','REMEDIAL SMP-SMA DAY 1 AKHWAT','REMEDIAL SMP-SMA DAY 1 IKHWAN'];
const day2 = day1.map(n=>n.replace('DAY 1','DAY 2'));
test('all day 1 before day 2 before ordinary classes, with alphabetical order within day',()=>{
 assert.deepEqual(orderClassScheduleOptions(regular,[...day2,...day1].reverse()),[...day1,...day2,...regular.slice().sort()]);
});
test('legacy names are prioritised until SQL rename, including unnumbered remedial',()=>{
 assert.deepEqual(orderClassScheduleOptions(regular,['REMEDIAL SD 2 IKHWAN','REMEDIAL SD 1 IKHWAN','REMEDIAL SD IKHWAN']),['REMEDIAL SD 1 IKHWAN','REMEDIAL SD 2 IKHWAN','REMEDIAL SD IKHWAN',...regular.slice().sort()]);
});
test('other temporary classes remain discoverable, no duplicates and no mutation',()=>{
 const input=[...regular,regular[0]]; const temp=[day1[0],day1[0],'EVENT IKHWAN'];
 assert.deepEqual(orderClassScheduleOptions(input,temp),[day1[0],...[...regular,'EVENT IKHWAN'].sort()]);
 assert.equal(input.length,4);assert.equal(temp.length,3);
});
test('master or no visible remedial preserves existing ordering',()=>{
 assert.deepEqual(orderClassScheduleOptions(regular,[]),regular.slice().sort());
});
test('Sunday Dec 13 defaults to the upcoming remedial week',()=>{
 assert.equal(buildRoomWeekDays(new Date(2026,11,13))[0].dateStr,'2026-12-14');
});
test('shared options are used for dropdown, search and empty-query suggestions, existing date filter retained',()=>{
 const src=readFileSync('src/components/JadwalKelas.tsx','utf8');
 assert.match(src,/orderClassScheduleOptions\(classes, visible\)/);
 assert.match(src,/scheduleViewMode === "MASTER" \? \[\] : visibleTemporaryClasses/);
 assert.match(src,/c\.active_until>=referenceSchoolDay/);
 assert.match(src,/return uniqueClasses\.filter\(/);
 assert.match(src,/uniqueClasses\.map\(/);
});
