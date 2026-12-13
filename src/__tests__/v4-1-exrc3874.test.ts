import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {buildTemporarySlots} from '../domain/schedule/temporaryClasses';
const src=readFileSync('src/components/TemporaryClassAdmin.tsx','utf8');
test('subject is a plain text input without browser correction or autocomplete',()=>{
 const field=src.match(/Mata pelajaran(<input[\s\S]*?\/>)/)?.[1]??'';
 for(const prop of ['type="text"','autoComplete="off"','spellCheck={false}','autoCorrect="off"','autoCapitalize="off"','value={e.subject}','subject:ev.currentTarget.value'])assert.ok(field.includes(prop),prop);
 assert.doesNotMatch(field,/onKeyDown|onBlur|onInput|readOnly|pattern|\.trim\(|\.toUpperCase\(/);
});
test('teacher availability computation and selectors are independent of subject edits',()=>{
 assert.match(src,/const times=useMemo\(.*\[normal,gender,selected,custom,count\]\)/);
 assert.match(src,/const optionsByPeriod=useMemo\(.*\[ready,availabilityDay,context,times,gender,normal\]\)/);
 assert.match(src,/const modify=useCallback\(/);
 assert.match(src,/const TemporaryTeacherFields=React.memo\(/);
 assert.match(src,/teacherIds=\{e.teacher_ids\} options=\{options\}/);
 assert.match(src,/teacher_ids:EMPTY_TEACHER_IDS,\.\.\.old\[key\],\.\.\.patch/);
 assert.match(src,/optionsByPeriod\[i\]\|\|EMPTY_OPTIONS/);
});
test('arbitrary subject text and separate daily entries survive slot construction',()=>{
 const dates=['2026-12-14','2026-12-15'];
 const rows=buildTemporarySlots(dates,'IKHWAN',null,{[dates[0]+'|1']:{subject:'Akidah Akhlak',teacher_ids:['a']},[dates[1]+'|2']:{subject:"Pemetaan Al-Qur'an / Remedial",teacher_ids:['b']}});
 assert.deepEqual(rows.map(r=>[r.schedule_date,r.period,r.subject,r.teacher_ids]),[[dates[0],1,'Akidah Akhlak',['a']],[dates[1],2,"Pemetaan Al-Qur'an / Remedial",['b']]]);
});
