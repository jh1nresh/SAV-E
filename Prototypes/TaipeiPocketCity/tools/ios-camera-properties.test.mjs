import test from 'node:test';
import assert from 'node:assert/strict';
import {connectIOSMap} from '../ios-map.js';

test('the iOS camera bridge preserves the latest pose through every four-event gesture trace', t => {
  t.mock.timers.enable({apis: ['setTimeout']});
  let elapsed = 0, wallOffset = 0;
  t.mock.method(performance, 'now', () => elapsed);
  t.mock.method(Date, 'now', () => 1_700_000_000_000 + elapsed + wallOffset);
  const actions = ['move', 'tick1', 'tick249', 'moveend', 'webglcontextlost', 'remove', 'clockBack', 'clockForward'];

  function check(trace) {
    wallOffset = 0;
    const events = new EventTarget(), canvas = new EventTarget();
    const emit = type => (type === 'webglcontextlost' ? canvas : events).dispatchEvent(new Event(type));
    let zoom = 12, boundsReads = 0, stopped = false;
    const map = {
      on: (type, fn) => events.addEventListener(type, fn),
      off: (type, fn) => events.removeEventListener(type, fn),
      getCanvas: () => canvas, getCenter: () => ({lng: 122, lat: 24}),
      getZoom: () => zoom, getBearing: () => -20, getPitch: () => 45,
      getBounds() {
        boundsReads++;
        return {getWest: () => 121, getEast: () => 123, getSouth: () => 23, getNorth: () => 25};
      },
    };
    const messages = [];
    const camera = () => [122, 24, zoom, -20, 45];
    const bridge = connectIOSMap(map, class {}, {postMessage(message) {
      assert.deepEqual(message.camera, camera(), trace.join(' '));
      assert.equal(message.viewportSerial, 7, trace.join(' '));
      messages.push({event: message.event, time: elapsed});
    }});
    bridge.update({viewportSerial: 7});
    let pending = false;
    for (const action of [...trace, 'tick250']) {
      const before = messages.length, reads = boundsReads;
      const lastReport = messages.at(-1)?.time ?? -Infinity;
      let expected;
      if (action === 'clockBack' || action === 'clockForward') {
        wallOffset += action === 'clockBack' ? -100_000 : 100_000;
      } else if (action.startsWith('tick')) {
        const delay = Number(action.slice(4));
        elapsed += delay;
        t.mock.timers.tick(delay);
        if (!stopped && pending && elapsed - lastReport >= 250) expected = 'camera';
      } else {
        if (action === 'move') zoom += 0.125;
        emit(action);
        if (action === 'remove') stopped = true;
        if (!stopped) {
          if (action === 'moveend') expected = 'move';
          if (action === 'webglcontextlost') expected = 'camera';
          if (action === 'move') {
            pending = true;
            if (elapsed - lastReport >= 250) expected = 'camera';
          }
        }
      }
      if (expected || stopped) pending = false;
      assert.deepEqual(messages.slice(before).map(msg => msg.event), expected ? [expected] : [], trace.join(' '));
      if (expected !== 'move') assert.equal(boundsReads, reads, trace.join(' '));
    }
    emit('remove');
  }

  function enumerate(prefix) {
    if (prefix.length === 4) {
      check(prefix);
      return;
    }
    for (const action of actions) enumerate([...prefix, action]);
  }
  enumerate([]);
});
