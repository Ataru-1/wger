// The move reminder, in the real watch code
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world } = require('./helpers');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

function counter(w, a) {
    return async (ms) => {
        const from = a.vibes.length;
        await w.run(ms);
        return a.vibes.slice(from).filter((v) => v.steps.length === 1).length;
    };
}

test('move reminder: when due, not at night, not in a run', async () => {
    const w = world(4);
    const a = new Watch(w).start();
    const count = counter(w, a);
    a.model.setFeel(2);
    assert.equal(await count(MINUTES), 0);
    a.moveBar = 2;
    a.localTime = 2 * 3600;
    assert.equal(await count(MINUTES), 0, 'asleep');
    a.localTime = 12 * 3600;
    a.dnd = true;
    assert.equal(await count(MINUTES), 0, 'do not disturb');
    a.dnd = false;
    a.startRun();
    assert.equal(await count(MINUTES), 0, 'running');
    a.model.run.finish(false);
    assert.equal(await count(MINUTES), 1);
});

test('move reminder: once an hour', async () => {
    const w = world(4);
    const a = new Watch(w).start();
    const count = counter(w, a);
    a.model.setFeel(2);
    a.moveBar = 2;
    assert.equal(await count(50 * MINUTES), 1);
    assert.equal(await count(11 * MINUTES), 1);
});

test('move reminder: off, and in the background', async () => {
    const w = world(4);
    const a = new Watch(w).start();
    const count = counter(w, a);
    a.model.setFeel(2);
    a.swipeLeft();
    a.choose('ALERTS');
    a.choose('SIT TOO LONG');
    a.choose('ALWAYS');
    assert.equal(a.background, 3600);
    a.choose('SIT TOO LONG');
    a.choose('OFF');
    assert.equal(a.background, null);
    a.moveBar = 2; // without "off" it would buzz at once
    assert.equal(await count(5 * MINUTES), 0);

    a.storage.set('move', '2');
    const service = a.app.getServiceDelegate()[0];
    service.onTemporalEvent();
    assert.equal(a.notification, 'Time to move');
    a.notification = null;
    a.localTime = 23.5 * 3600;
    a.storage.delete('moveLooked');
    service.onTemporalEvent();
    assert.equal(a.notification, null);
});
