import { test } from 'node:test';
import assert from 'node:assert/strict';
import { isClockNow } from '../domain/schedule/workspaceOverview';

const at = (clock: string) => { const [h, m] = clock.split(':').map(Number); return h * 60 + m; };

test('the pointer follows the lesson clock: start counts, end belongs to the next lesson', () => {
  assert.equal(isClockNow('08:40 - 09:40', at('08:39')), false);
  assert.equal(isClockNow('08:40 - 09:40', at('08:40')), true);
  assert.equal(isClockNow('08:40 - 09:40', at('09:39')), true);
  assert.equal(isClockNow('08:40 - 09:40', at('09:40')), false);
});

test('a missing or unreadable lesson time never gets a pointer', () => {
  for (const clock of [undefined, '', '—', '08:40', '09:40 - 08:40']) assert.equal(isClockNow(clock, at('09:00')), false);
});
