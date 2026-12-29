// Sharing while closed together with the move reminder
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { MINUTES, switchOff, from, two } = require('./closed-helpers');

test('together with the move reminder: one event, still once an hour', async (t) => {
    const [w, a] = await two(t, 19);
    a.storage.set('move', '2');
    a.G.Schedule.update(false);
    assert.equal(a.background, 3600);
    a.close();
    assert.equal(a.background, 300);
    a.moveBar = 2;
    await w.run(125 * MINUTES);
    assert.equal(a.notifications.filter((n) => n.startsWith('Time to move')).length, 3);
    a.open();
    assert.equal(a.background, 3600);
    const count = from(w, a).length;
    switchOff(a);
    await w.run(MINUTES);
    a.close();
    assert.equal(a.background, 3600);
    const later = from(w, a).length;
    await w.run(61 * MINUTES);
    assert.ok(later > count);
    assert.equal(from(w, a).length, later, 'the reminder sends nothing');
});
