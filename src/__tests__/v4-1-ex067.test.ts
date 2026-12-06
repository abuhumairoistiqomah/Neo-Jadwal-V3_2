import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {compareExamRoomCodes,sortExamRoomCodes} from '../domain/examRoomOrder';
test('all 42 exam rooms sort numerically, not lexicographically',()=>{
 const expected=Array.from({length:42},(_,i)=>`ROOM ${i+1}`);
 const input=[...expected].sort();const original=[...input];
 assert.deepEqual(sortExamRoomCodes(input),expected);
 assert.deepEqual(input,original);
});
test('natural sort preserves original room identity, leading zeros and named rooms',()=>{
 const input=['ROOM 100','ROOM 02','ROOM 10','ROOM 1','ROOM 9','LAB 12','LAB 2'];
 assert.deepEqual(sortExamRoomCodes(input),['LAB 2','LAB 12','ROOM 1','ROOM 02','ROOM 9','ROOM 10','ROOM 100']);
 assert.equal(compareExamRoomCodes('ROOM 1','ROOM 1'),0);
 assert.notEqual(compareExamRoomCodes('ROOM 1','ROOM 01'),0);
});
test('both exam room selectors and schedule reads share numeric sorting after validation',()=>{
 const read=(p:string)=>readFileSync(p,'utf8');
 const repo=read('src/infrastructure/repositories/examScheduleRepository.ts');
 const edit=read('src/infrastructure/repositories/examMaintenanceRepository.ts');
 assert.match(repo,/rooms:sortExamRoomCodes\(data.rooms\)/);
 assert.match(edit,/rooms:sortExamRoomCodes\(data.rooms\)/);
 assert.match(repo,/a.exam_date.localeCompare\(b.exam_date\)\|\|a.start_time.localeCompare\(b.start_time\)\|\|compareExamRoomCodes\(a.room_code,b.room_code\)/);
 assert.match(read('src/components/ExamScheduleWorkspace.tsx'),/dir.rooms.map/);
 assert.match(read('src/components/ExamScheduleEditor.tsx'),/current.rooms.map/);
});
