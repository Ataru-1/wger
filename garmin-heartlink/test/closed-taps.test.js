// Taps for a friend whose app is closed
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { linkTo, countPlays, idOf, messageOf } = require('./helpers');
const { SECONDS, MINUTES, age, PULSE, two } = require('./closed-helpers');

test('a tap waits for a closed app, comes as a notification once, and is felt when the app opens', async (t) => {
    const [w, a, b] = await two(t, 6);
    a.close();
    await w.run(30 * SECONDS);
    b.tapHeart();
    assert.equal(b.status(), 'WAITING: ABOUT 5 MIN');
    const said = new Set();
    for (let i = 0; i < 24; i++) { await w.run(30 * SECONDS); said.add(b.status()); }
    assert.deepEqual(a.notifications, [PULSE('Bo')]);
    assert.ok(a.backgroundDone && a.backgroundRuns === 2);
    assert.ok(!said.has('BO FELT IT') && !said.has('Ana FELT IT'));
    assert.equal(linkTo(b).closed.tapId, 0, 'b knows that it has arrived');
    a.open();
    const plays = countPlays(a);
    await w.run(20 * SECONDS);
    assert.deepEqual(plays, [92]);
    a.close();
    await w.run(11 * MINUTES);
    a.open();
    const again = countPlays(a);
    await w.run(20 * SECONDS);
    assert.deepEqual([again, a.notifications.length], [[], 1]);
});

test('the sender sees that it has arrived', async (t) => {
    const [w, a, b] = await two(t, 7);
    a.close();
    await w.run(30 * SECONDS);
    b.tapHeart();
    assert.ok(await w.until(() => b.status() === 'Ana GOT IT', 12 * MINUTES));
    assert.equal(a.notifications.length, 1);
});

test('opened before the background looks: message and heartbeat, no notification', async (t) => {
    const [w, a, b] = await two(t, 8);
    a.close();
    await w.run(30 * SECONDS);
    b.tapHeart();
    await w.run(30 * SECONDS);
    a.open();
    const plays = countPlays(a);
    assert.ok(await w.until(() => messageOf(a) === 'Bo', 15 * SECONDS));
    await w.run(12 * MINUTES);
    assert.deepEqual([plays, a.notifications], [[92], []]);
    assert.equal(linkTo(b).closed.tapId, 0);
});

test('a live tap whose answer got lost is not felt again when the app is closed', async (t) => {
    const [w, a, b] = await two(t, 9);
    const plays = countPlays(a);
    b.tapHeart();
    assert.ok(await w.until(() => plays.length === 1, 20 * SECONDS));
    // The answer never reaches Bo
    w.answer = (watch, data) => (watch === b ? { mail: [null, null] } : data);
    a.close();
    linkTo(b)._tapBeats = [];
    linkTo(b)._tapAt = b.now();
    assert.ok(await w.until(() => linkTo(b).closed.tapId !== 0, MINUTES), 'now it waits');
    await w.run(11 * MINUTES);
    assert.deepEqual(a.notifications, []);
    assert.equal(linkTo(b).closed.tapId, 0);
});

test('both closed: the tap goes on with the background of the sender', async (t) => {
    const [w, a, b] = await two(t, 10);
    a.close();
    a.phone = false;
    await w.run(30 * SECONDS);
    b.tapHeart();
    b.close();
    await w.run(6 * MINUTES);
    a.phone = true;
    await w.run(6 * MINUTES);
    assert.deepEqual([a.notifications, b.notifications], [[PULSE('Bo')], []]);
});

test('nobody takes it: after 15 minutes it is gone, on the server too', async (t) => {
    const [w, a, b] = await two(t, 11);
    a.close();
    await w.run(30 * SECONDS);
    a.phone = false;
    b.tapHeart();
    assert.ok(await w.until(() => b.status() === 'NOT DELIVERED', 16 * MINUTES));
    a.phone = true;
    await w.run(6 * MINUTES);
    assert.deepEqual(a.notifications, []);
    a.phone = false;
    b.phone = false;
    await w.run(16 * MINUTES);
    a.phone = true;
    a.open();
    await w.run(MINUTES);
    assert.ok(!(await w.relay.memory()).includes(idOf(b)));
});

test('asleep or do not disturb: no notification, sharing goes on, the tap is not lost before its time', async (t) => {
    const [w, a, b] = await two(t, 12);
    a.close();
    a.dnd = true;
    await w.run(30 * SECONDS);
    b.tapHeart();
    await w.run(7 * MINUTES);
    assert.deepEqual(a.notifications, []);
    assert.notEqual(linkTo(b).closed.tapId, 0, 'not said to have arrived');
    assert.ok(age(b) !== null);
    a.dnd = false;
    await w.run(5 * MINUTES);
    assert.deepEqual(a.notifications, [PULSE('Bo')]);
});
