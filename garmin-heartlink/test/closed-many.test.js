// Sharing while closed with many friends, and what the server sees
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { circle, online, nameOf, URL } = require('./helpers');
const { SECONDS, MINUTES, switchOn, age, from, PULSE, two } = require('./closed-helpers');

test('eight friends: two requests in one run, all see it, all taps arrive', async (t) => {
    const w = online(t, 18);
    w.near = false;
    w.drawMs = 5000;
    const names = Array.from({ length: 8 }, (_, i) => `F${i}`);
    const [a, ...friends] = circle(w, Object.fromEntries([['Ana', 71], ...names.map((n, i) => [n, 80 + i])]), names.map((n) => ['Ana', n]), { url: URL });
    [a, ...friends].forEach(switchOn);
    await w.run(100 * SECONDS);
    a.close();
    const count = from(w, a).length;
    await w.run(20 * SECONDS);
    friends.forEach((f) => f.tapHeart());
    await w.run(6 * MINUTES);
    const sent = from(w, a).slice(count);
    assert.equal(sent.length, 2);
    assert.ok(sent.every((r) => r.body.mail.length === 4 && JSON.stringify(r.body).length < 1024));
    assert.ok(sent[1].at - sent[0].at < 5 * SECONDS);
    assert.deepEqual([...a.notifications].sort(), names.map(PULSE));
    friends.forEach((f) => assert.equal(age(f), age(friends[0])));
    // A slow server: only one request fits into a run, and they take turns
    w.requestMs = 16 * SECONDS;
    const before = from(w, a).length;
    await w.run(10.5 * MINUTES);
    const rooms = from(w, a).slice(before).map((r) => r.body.mail[0].slice(0, 32));
    assert.equal(rooms.length, 2);
    assert.notEqual(rooms[0], rooms[1]);
});

test('the server sees the same size and rhythm with and without taps, and nothing readable', async (t) => {
    const seen = [];
    for (const taps of [false, true]) {
        const [w, a, b] = await two(t, 20);
        a.close();
        await w.run(30 * SECONDS);
        if (taps) b.tapHeart();
        await w.run(4 * MINUTES);
        seen.push(JSON.stringify(w.later.map((r) => [r.at, r.body.mail.map((m) => [m.slice(0, 32), m.length])])));
        assert.ok(!(await w.relay.memory()).includes('Ana'));
        assert.equal(nameOf(b), 'Ana');
    }
    assert.equal(seen[0], seen[1]);
});
