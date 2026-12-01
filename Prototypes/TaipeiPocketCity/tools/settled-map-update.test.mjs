import {test} from 'node:test';
import assert from 'node:assert/strict';
import {installSettledMapUpdate} from '../settled-map-update.js';

function fixture(settleCamera = true) {
  const listeners = new Map();
  let updates = 0;
  const map = {
    moving: false,
    isMoving() { return this.moving; },
    on(event, fn) {
      if (!listeners.has(event)) listeners.set(event, new Set());
      listeners.get(event).add(fn);
    },
    once(event, fn) {
      const once = () => { this.off(event, once); fn(); };
      this.on(event, once);
    },
    off(event, fn) { listeners.get(event)?.delete(fn); },
    fire(event) { for (const fn of [...listeners.get(event) ?? []]) fn(); },
  };
  const refresh = installSettledMapUpdate(map, () => updates++, settleCamera);
  return {map, refresh, count: () => updates, listeners};
}

test('600 native movement events do no collision work; settled camera and placed symbols refresh', () => {
  const {map, refresh, count} = fixture();
  refresh();
  map.moving = true;
  for (let i = 0; i < 600; i++) {
    map.fire('move');
    refresh(); // Async street data/account/filter updates also wait.
  }
  assert.equal(count(), 1);
  map.moving = false;
  map.fire('moveend');
  assert.equal(count(), 2);
  map.fire('idle');
  assert.equal(count(), 3);
});

test('web movement behavior and immediate stationary data updates remain available', () => {
  const {map, refresh, count} = fixture(false);
  map.moving = true;
  for (let i = 0; i < 600; i++) map.fire('move');
  assert.equal(count(), 600);
  refresh();
  assert.equal(count(), 601);
});

test('remove detaches listeners and invalidates captured async refresh callbacks', () => {
  const {map, refresh, count, listeners} = fixture();
  map.fire('remove');
  refresh();
  map.fire('moveend');
  map.fire('idle');
  assert.equal(count(), 0);
  assert.equal([...listeners.values()].reduce((n, values) => n + values.size, 0), 0);
});

test('all event sequences through depth 6 obey the camera/disposal model', () => {
  const events = ['start', 'move', 'end', 'idle', 'data', 'remove'];
  // Exhaustive bounded model check, not a proof for arbitrary browser execution.
  for (let code = 0; code < events.length ** 6; code++) {
    const {map, refresh, count} = fixture();
    let n = code, moving = false, removed = false, expected = 0;
    const trace = [];
    for (let step = 0; step < 6; step++) {
      const event = events[n % events.length];
      n = Math.floor(n / events.length);
      trace.push(event);
      if (event === 'start') moving = map.moving = true;
      if (event === 'end') moving = map.moving = false;
      if (event === 'remove') removed = true;
      if (!removed && !moving && ['end', 'idle', 'data'].includes(event)) expected++;
      if (event === 'data') refresh();
      else map.fire(event === 'end' ? 'moveend' : event);
      assert.equal(count(), expected, trace.join(' → '));
    }
  }
});
