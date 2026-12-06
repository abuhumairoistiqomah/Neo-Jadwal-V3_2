import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const ui=readFileSync('src/components/Dashboard.tsx','utf8');
const css=readFileSync('src/index.css','utf8');
const rc=css.slice(css.indexOf('/* V4 RC01'));

test('calendar period detail is a separate wrapping layout without a non-shrinking label',()=>{
  assert.match(ui,/className="neo-calendar-period-detail[^"\n]*"/);
  assert.match(ui,/className="neo-calendar-period-label[^"\n]*">🎉 Kalender Akademik:<\/span>/);
  assert.doesNotMatch(ui,/className="neo-calendar-period-label[^"\n]*shrink-0/);
  assert.match(ui,/className="neo-calendar-period-copy">[\s\S]*?period\.academicEvent\.nama_kegiatan[\s\S]*?period\.academicEvent\.tipe[\s\S]*?period\.academicEvent\.keterangan/);
  assert.match(rc,/\.neo-calendar-period-copy\s*\{[^}]*min-width:0/);
  assert.match(rc,/@media\(max-width:639px\)[\s\S]*?\.neo-calendar-period-detail\s*\{[^}]*flex-direction:column/);
});
test('both teacher and class timelines use scoped compact cards including empty slots',()=>{
  assert.equal((ui.match(/className="neo-dashboard-timeline /g)||[]).length,2);
  assert.equal((ui.match(/className="neo-timeline-entry /g)||[]).length,3);
  assert.equal((ui.match(/className=\{?`?"?neo-timeline-card /g)||[]).length,3);
  assert.equal((ui.match(/className="neo-timetable-panel /g)||[]).length,2);
  assert.match(rc,/\.neo-timeline-card\s*\{\s*overflow-wrap:anywhere/);
  assert.match(rc,/\.neo-timeline-entry>div:first-child\s*\{[^}]*inset-inline-start:-23px/);
});
test('calendar notice and teacher profile wrap long content without clipping or hiding the page overflow',()=>{
  for(const marker of ['neo-calendar-notice','neo-calendar-notice-heading','neo-calendar-notice-title','neo-calendar-notice-card','neo-timeline-note'])assert.ok(ui.includes(marker),marker);
  assert.match(rc,/\.neo-calendar-notice-title\s*\{\s*flex-wrap:wrap/);
  assert.match(rc,/\.neo-teacher-profile>div>div[^}]*overflow-wrap:anywhere/);
  assert.doesNotMatch(rc,/overflow(?:-x)?:\s*(?:hidden|clip)/);
  assert.doesNotMatch(ui,/className="neo-timeline-note[^"\n]*truncate/);
});
test('calendar display decisions and existing effective time / daily hide callbacks remain wired',()=>{
  assert.match(ui,/period\.isAcademicEvent && period\.academicEvent && \(/);
  assert.match(ui,/onClick=\{toggleCalendarDetails\}/);
  assert.match(ui,/\{showCalendarDetails && \(/);
  assert.match(ui,/resolveDashboardClassTime\(/);
  assert.match(ui,/onEditSchedule\(canonicalItems, \{ initialDate: selectedDate \}\)/);
});
