// What the server learns, and what happens when it lies. Real watch code, real server.py.
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, Relay, URL, world, route, friendRate, countPlays, paired } = require('./helpers');
const { $ } = require('./watch');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;
const CODE = 'k7m2p9xw4tq8rb5nh3cd';
const BEATS = [811, 823, 817, 829];

function start(w, name, hr, storage = new Map()) {
    const watch = new Watch(w, { ant: false, storage, properties: { serverUrl: URL, pairCode: CODE, myName: name } }).start();
    watch.hr = hr;
    watch.beats = BEATS;
    return watch;
}

async function connected(t, seed) {
    const relay = new Relay();
    t.after(() => relay.stop());
    const w = world(seed, { relay });
    const [a, b] = [start(w, 'Anastasia', 74), start(w, 'Bo', 73)];
    assert.ok(await w.until(() => friendRate(a) === 73 && friendRate(b) === 74, MINUTES));
    return [w, a, b, relay];
}

//! Everything that must not be readable, as text and as the bytes in hex
function secrets(watch) {
    const { G } = watch;
    const secret = G.Keys.fromCode(CODE);
    const names = ['Anastasia', CODE].flatMap((x) => [x, Buffer.from(x).toString('hex')]);
    const beats = [BEATS.join(), BEATS.map((x) => x.toString(16).padStart(4, '0')).join('')];
    return [...names, ...beats, G.Keys.toHex(secret), G.Keys.toHex(G.Keys.radioRoot(secret)), G.Keys.toHex(G.Keys.serverRoot(secret))];
}

test('nothing readable in what the server gets or holds, by code and by pairing', async (t) => {
    const [w, a, b, relay] = await connected(t, 1);
    a.tapHeart();
    await w.run(20 * SECONDS);
    a.hr = null;
    await w.run(20 * SECONDS);
    const [c, d] = await paired(world(2, { relay }), { url: URL });
    c.world.time = w.time;
    c.world.near = false;
    c.tapHeart();
    await c.world.run(30 * SECONDS);
    const stored = JSON.parse(c.storage.get('friends'))[0];
    assert.ok(relay.seen.some((body) => body.room === stored.room), 'the paired watches did use it');
    assert.equal(friendRate(d), 71);

    const everything = JSON.stringify(relay.seen) + await relay.memory();
    for (const x of [...secrets(a), stored.root, stored.serverRoot]) {
        assert.ok(!everything.includes(x), x);
    }
    for (const body of relay.seen) {
        assert.deepEqual(Object.keys(body), ['room', 'id', 'blob']);
        assert.match(body.room, /^[0-9a-f]{32}$/);
        assert.match(body.blob, /^[0-9a-f]{320}$/, 'one size, with or without pulse and tap');
    }
    // Random looking: no block ever repeats, though the content hardly changes
    const blocks = relay.seen.flatMap((body) => body.blob.match(/.{32}/g));
    assert.equal(new Set(blocks).size, blocks.length);
    assert.equal(b.G.Keys.serverRoom(b.G.Keys.fromCode(CODE)), relay.seen[0].room);
});

test('the rhythm of the requests does not show a tap, a run or a missing pulse', async (t) => {
    const [w, a, , relay] = await connected(t, 3);
    await w.run(10 * SECONDS);
    const id = JSON.parse(a.storage.get('deviceId'));
    const times = [];
    const { sync } = relay;
    relay.sync = function (now, body) { if (body && body.id === id) times.push(now); return sync.call(this, now, body); };
    await w.run(10 * SECONDS);
    a.tapHeart();
    await w.run(20 * SECONDS);
    a.hr = null;
    await w.run(10 * SECONDS);
    a.key();
    await w.run(10 * SECONDS);
    const gaps = times.slice(1).map((x, i) => x - times[i]);
    assert.ok(gaps.length > 15);
    assert.ok(Math.max(...gaps) - Math.min(...gaps) <= 100, gaps.join());
});

test('changed, cut, foreign, reflected and mislabelled blobs are not shown', async (t) => {
    const [w, a, , relay] = await connected(t, 4);
    const flip = (blob, i) => blob.slice(0, i) + (parseInt(blob[i], 16) ^ 1).toString(16) + blob.slice(i + 1);
    const other = start(world(5, { relay }), 'Bo', 99);
    other.properties.pairCode = 'another-code-of-somebody';
    other.model.link.reload();
    const foreign = () => other.model.link._session.seal($.create(other.G.Mail, []), 0);
    const mine = JSON.parse(a.storage.get('deviceId'));
    const own = () => relay.seen.filter((x) => x.id === mine).pop().blob;
    const lies = {
        iv: (f) => ({ ...f, blob: flip(f.blob, 5) }),
        content: (f) => ({ ...f, blob: flip(f.blob, 100) }),
        tag: (f) => ({ ...f, blob: flip(f.blob, 319) }),
        short: (f) => ({ ...f, blob: f.blob.slice(2) }),
        'no hex': (f) => ({ ...f, blob: 'zz'.repeat(160) }),
        'no text': (f) => ({ ...f, blob: 7 }),
        'another key': (f) => ({ ...f, blob: foreign() }),
        'my own': () => ({ id: mine, age: 0, blob: own() }),
        'my own as the friend': (f) => ({ ...f, blob: own() }),
        'wrong sender': (f) => ({ ...f, id: '0123456789abcdef' }),
        'negative age': (f) => ({ ...f, age: -100000 }),
        'old format': () => ({ name: 'Eve', hr: 99, age: 0 }),
        nothing: () => ({}),
    };
    for (const [name, lie] of Object.entries(lies)) {
        w.answer = (watch, data) => (watch === a && data.friend ? { friend: lie(data.friend) } : data);
        const seen = new Set();
        const plays = countPlays(a);
        for (let i = 0; i < 20; i++) { await w.run(SECONDS); seen.add(friendRate(a)); }
        assert.equal(friendRate(a), null, name);
        assert.ok([...seen].every((x) => x === 73 || x === null), name);
        assert.equal(plays.length, 0, name);
        assert.equal(a.model.link.friendName, 'Bo', name);
        w.answer = null;
        assert.ok(await w.until(() => friendRate(a) === 73, 20 * SECONDS), `${name}: works again afterwards`);
    }
});

test('replay: a recorded message is never current again, also after a restart', async (t) => {
    const [w, a, b] = await connected(t, 6);
    const recorded = [];
    w.answer = (watch, data) => { if (watch === a && data.friend) recorded.push(data.friend); return data; };
    b.tapHeart();
    await w.run(20 * SECONDS);
    b.stop();
    const replay = (list) => { let i = 0; return (watch, data) => (watch === a ? { friend: { ...list[i++ % list.length], age: 0 } } : data); };

    let plays = countPlays(a);
    w.answer = replay(recorded.slice(-1));
    await w.run(16 * SECONDS);
    assert.equal(friendRate(a), null, 'the last one again and again');
    w.answer = replay(recorded);
    for (let i = 0; i < 90; i++) { await w.run(SECONDS); assert.equal(friendRate(a), null, 'all of them'); }
    assert.equal(plays.length, 0);

    // The friend starts again. What was recorded before must not come back in between.
    w.answer = null;
    const b2 = start(w, 'Bo', 88, b.storage);
    assert.ok(await w.until(() => friendRate(a) === 88, MINUTES));
    w.answer = replay(recorded);
    await w.run(16 * SECONDS);
    assert.equal(friendRate(a), null);

    a.stop();
    const a2 = start(w, 'Anastasia', 74, a.storage);
    plays = countPlays(a2);
    w.answer = (watch, data) => (watch === a2 ? { friend: { ...recorded[Math.floor(w.random() * recorded.length)], age: 0 } } : data);
    for (let i = 0; i < 60; i++) { await w.run(SECONDS); assert.equal(friendRate(a2), null, 'after my restart'); }
    assert.equal(plays.length, 0);
    w.answer = null;
    assert.ok(await w.until(() => friendRate(a2) === 88 && friendRate(b2) === 74, MINUTES), 'no lasting harm');
});

test('a friend who restarts: messages of the earlier start do not come back', async (t) => {
    const [w, a, b] = await connected(t, 7);
    const early = [];
    w.answer = (watch, data) => { if (watch === a && data.friend) early.push(data.friend); return data; };
    await w.run(6 * SECONDS);
    b.stop();
    w.answer = (watch, data) => { if (watch === a && data.friend && data.friend.age > 1) return { friend: null }; return data; };
    const b2 = start(w, 'Bo', 91, b.storage);
    assert.ok(await w.until(() => friendRate(a) === 91, MINUTES));
    // Not a minute old, so only the retired salt stops these
    let i = 0;
    w.answer = (watch, data) => (watch === a ? { friend: { ...early[i++ % early.length], age: 0 } } : data);
    for (let k = 0; k < 14; k++) { await w.run(SECONDS); assert.notEqual(friendRate(a), 73); }
    assert.equal(friendRate(b2), 74);
});

test('a server that holds messages back can do so for a minute, not longer', async (t) => {
    const [w, a, b] = await connected(t, 8);
    const queue = [];
    w.answer = (watch, data) => {
        if (watch !== a || !data.friend) return data;
        queue.push({ at: w.time, friend: { ...data.friend, age: 0 } });
        const due = queue.filter((x) => w.time - x.at >= 80 * SECONDS).pop();
        return { friend: due ? due.friend : null };
    };
    await w.run(20 * SECONDS);
    b.tapHeart();
    const plays = countPlays(a);
    for (let i = 0; i < 150; i++) { await w.run(SECONDS); assert.equal(friendRate(a), null); }
    assert.equal(plays.length, 0);
});

test('a lost answer neither loses nor repeats a tap', async (t) => {
    const [w, a, b] = await connected(t, 9);
    const plays = [countPlays(a), countPlays(b)];
    for (let i = 0; i < 10; i++) {
        const count = new Map([[a, i], [b, i + 1]]); // every second answer to each watch
        w.answer = (watch, data) => { count.set(watch, count.get(watch) + 1); return count.get(watch) % 2 ? null : data; };
        a.tapHeart();
        b.tapHeart();
        await w.run(40 * SECONDS);
        w.answer = null;
        await w.run(20 * SECONDS);
    }
    assert.deepEqual(plays.map((p) => p.length), [10, 10]);
});

test('remove a friend while an answer is on the way: keys gone, not another request', async (t) => {
    const relay = new Relay();
    t.after(() => relay.stop());
    const w = world(10, { relay });
    const [a, b] = await paired(w, { url: URL });
    w.near = false;
    assert.ok(await w.until(() => route(a) === 2 && route(b) === 2 && a.model.link.friendName === 'Bo', 2 * MINUTES));
    await w.until(() => a.model.link._inFlight, 5 * SECONDS);
    const stored = JSON.parse(a.storage.get('friends'))[0];
    const { requests } = a;
    a.swipeLeft();
    a.choose('FRIENDS');
    a.choose('Bo');
    a.choose('REMOVE');
    a.choose('REMOVE');
    await w.run(2 * MINUTES);
    assert.equal(a.requests, requests);
    assert.equal(friendRate(a), null);
    assert.equal(friendRate(b), null);
    assert.equal(a.model.link._session, null);
    const left = [...a.storage.values()].join();
    for (const key of [stored.root, stored.room, stored.serverRoot]) assert.ok(!left.includes(key));
    assert.ok(!(await relay.memory()).includes(JSON.parse(a.storage.get('deviceId'))), 'and the server has forgotten it');
});
