// High pulse alerts and breathing, in the real watch code
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world } = require('./helpers');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

const alertKind = (w) => (w.top().view.kind === undefined ? 0 : w.top().view.kind);

test('high rate at rest: alert, breathing, later the safety message', async () => {
    const w = world(1);
    const a = new Watch(w).start();
    await w.run(30 * SECONDS);
    a.profile.sleepTime = null;
    a.model._movedAt -= 10 * MINUTES;
    a.hr = 140;
    assert.ok(await w.until(() => alertKind(a) === 4, 40 * SECONDS));
    await w.run(3 * SECONDS); // the alert buzz is over
    a.tap(195, 195);
    assert.ok(a.model.isBreathing);
    const before = a.vibes.length;
    await w.run(59 * SECONDS);
    const cues = a.vibes.slice(before);
    assert.equal(cues.length, 12, '6 breaths a minute, and no heartbeat vibration in between');
    assert.ok(await w.until(() => alertKind(a) === 5, 6 * MINUTES));
    const words = a.draw().filter((d) => d[0] === 'text').map((d) => d[4]).join(' ');
    assert.match(words, /Chest pain, fainting or trouble breathing\? Call emergency services now\./);
    a.back();
    a.back();
    assert.equal(a.views.length, 1);
    await w.run(20 * MINUTES);
    assert.equal(a.views.length, 1, 'said once');
});
