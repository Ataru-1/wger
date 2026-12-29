// Over the phone, with the real server.py
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, Relay, DIRECT, PHONE, URL, world, route, friendRate, linkTo, nameOf, countPlays, paired, bothDirect } = require('./helpers');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

test('no ANT at all: shared code and phone', async (t) => {
    const relay = new Relay();
    t.after(() => relay.stop());
    const w = world(100, { relay });
    const properties = { serverUrl: `${URL}/`, pairCode: 'k7m2p9xw4tq8rb5nh3cd' };
    const a = new Watch(w, { ant: false, properties: { ...properties, myName: 'Ana' } }).start();
    const b = new Watch(w, { ant: false, properties: { ...properties, myName: 'Bo' } }).start();
    b.hr = 88;
    assert.ok(await w.until(() => route(a) === PHONE && friendRate(a) === 88, MINUTES));
    assert.ok(await w.until(() => nameOf(a) === 'Bo', 10 * SECONDS));
    const plays = countPlays(b);
    a.tapHeart();
    assert.ok(await w.until(() => a.status() === 'Bo FELT IT', 20 * SECONDS));
    await w.run(MINUTES);
    assert.equal(plays.length, 1);
    a.phone = false;
    await w.run(20 * SECONDS);
    assert.equal(a.status(), 'NO PHONE');
    assert.ok(relay.seen.every((body) => !JSON.stringify(body).includes(properties.pairCode)), 'the server never gets the shared code');
});

test('from near to far and back: taps once, no gap in the friend rate', async (t) => {
    const relay = new Relay();
    t.after(() => relay.stop());
    const w = world(110, { relay });
    w.time = 1e6;
    const [a, b] = await paired(w, { url: URL });
    await w.until(bothDirect(a, b), 2 * MINUTES);
    await w.run(MINUTES);
    const plays = countPlays(b);
    let taps = 0;
    let gaps = 0;
    const seen = new Set();
    for (let i = 0; i < 240; i++) {
        if (i % 40 === 0) w.near = !w.near;
        if (i % 12 === 5) { a.tapHeart(); taps++; }
        await w.run(SECONDS);
        seen.add(route(b));
        if (friendRate(b) === null) gaps++;
    }
    assert.ok(seen.has(DIRECT) && seen.has(PHONE));
    assert.equal(gaps, 0);
    assert.equal(plays.length, taps);
    const stored = JSON.parse(a.storage.get('friends'))[0];
    assert.ok(relay.seen.every((body) => !JSON.stringify(body).includes(stored.root) && !JSON.stringify(body).includes(stored.serverRoot)), 'the server never gets a key');
    assert.ok(relay.seen.some((body) => body.mail.some((x) => x.startsWith(stored.room))));
});

test('radio that delivers late: the same tap by both routes plays once', async (t) => {
    const relay = new Relay();
    t.after(() => relay.stop());
    const w = world(120, { relay });
    w.time = 2e6;
    const [a, b] = await paired(w, { url: URL });
    await w.until(bothDirect(a, b), 2 * MINUTES);
    const plays = countPlays(b);
    const { direct } = linkTo(b);
    const { open } = direct;
    // Taps get through by radio only 10 seconds late
    let hold = 0;
    direct.open = function (p) {
        const m = open.call(this, p);
        if (m !== null && m >> 22 === 1) { hold = hold || w.time; if (w.time - hold < 10000) return null; }
        return m;
    };
    a.tapHeart();
    await w.run(40 * SECONDS);
    assert.equal(plays.length, 1);
    assert.ok(relay.seen.length > 0);
    assert.ok(hold > 0, 'and by radio');
});
