// A lying, slow or sleeping server, clocks, and other friends
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { circle, online, linkTo, toggleSharing, removeFriend, idOf, nameOf, URL } = require('./helpers');
const { SECONDS, MINUTES, switchOn, switchOff, age, from, PULSE, two } = require('./closed-helpers');
const { $ } = require('./watch');

test('the server repeats, reflects, delays and changes: nothing old, foreign or double is taken', async (t) => {
    const [w, a, b] = await two(t, 13);
    const recorded = [];
    w.answerLater = (watch, data) => { if (watch === a && data.mail && data.mail[0]) recorded.push(data.mail[0]); return data; };
    a.close();
    await w.run(30 * SECONDS);
    b.tapHeart();
    await w.run(6 * MINUTES);
    assert.deepEqual(a.notifications, [PULSE('Bo')]);
    // Storage is what survives a restart of the watch. Every recording again, first and last.
    let i = 0;
    w.answerLater = (watch, data) => (watch === a ? { mail: [recorded[i++ % recorded.length], null] } : data);
    const before = a.storage.get(`closed-${linkTo(b).friend.id}`);
    await w.run(11 * MINUTES);
    assert.ok(i > 1);
    assert.equal(a.notifications.length, 1);
    const id = JSON.parse(a.storage.get('friends'))[0].id;
    const state = a.storage.get(`closed-${id}`);
    // Changed, cut, foreign, my own
    const good = recorded[recorded.length - 1];
    const own = from(w, a).pop().body.mail[0].slice(32);
    for (const bad of [good.slice(0, 40) + (good[40] === 'A' ? 'B' : 'A') + good.slice(41), good.slice(0, -4), 'f'.repeat(16) + good.slice(16), `${idOf(a)}00${own}`, `${idOf(b)}00${own}`, 'full', 7, null]) {
        w.answerLater = (watch, data) => (watch === a ? { mail: [bad, null] } : data);
        await w.run(5 * MINUTES);
        assert.equal(a.storage.get(`closed-${id}`), state);
    }
    assert.equal(a.notifications.length, 1);
    assert.ok(before === undefined || typeof before === 'string');
    // Held back for longer than 15 minutes
    const held = [];
    w.answerLater = (watch, data) => { if (watch !== a) return data; held.push(data.mail[0]); return { mail: [held.length > 4 ? held[0] : null, null] }; };
    b.tapHeart();
    await w.run(40 * MINUTES);
    assert.equal(a.notifications.length, 1);
});

test('a message counts once, up to 15 minutes, and not from far ahead', async (t) => {
    const [, a, b] = await two(t, 21);
    const [mine, theirs] = [linkTo(a).closed, linkTo(b).closed];
    const clock = a.seconds();
    const write = (number, at) => `${idOf(b)}00${theirs.seal(idOf(b), number, 80, at, at).slice(32)}`;
    const read = (answer, now) => mine.read(answer, idOf(a), now);
    const first = write(100000, clock);
    const second = write(100001, clock);
    assert.notEqual(read(first, clock + 900), null);
    assert.equal(read(first, clock + 901), null);
    assert.notEqual(read(first, clock - 300), null);
    assert.equal(read(first, clock - 301), null);
    assert.equal(read(`${idOf(a)}00${mine.seal(idOf(a), 1, 80, clock, clock).slice(32)}`, clock), null, 'my own');
    mine.accept(read(second, clock), clock);
    assert.equal(read(second, clock), null);
    assert.equal(read(first, clock), null, 'an older one does not replace a newer one');
});

test('live messages and those for closed apps cannot be exchanged', async (t) => {
    const [w, a, b] = await two(t, 14);
    const { friend, closed } = linkTo(a);
    const sent = w.requested.filter((r) => r.id === idOf(b)).pop().mail.find((m) => m.startsWith(friend.room)).slice(32);
    const left = from(w, b).pop().body.mail.find((m) => m.startsWith(closed.room)).slice(32);
    assert.notEqual(friend.room, closed.room);
    assert.equal(closed.read(`${idOf(b)}00${sent}`, idOf(a), a.seconds()), null);
    const session = $.create(a.G.ServerSession, [friend.serverRoot, idOf(a)]);
    assert.equal(session.open(idOf(b), left, a.now()), null);
    assert.equal(session.isMeeting, false);
    assert.equal(sent.length, left.length);
    // Not only the version, the keys too
    const keysOf = (root) => $.create(a.G.EnvelopeKeys, [root, idOf(b)]);
    assert.equal(a.G.Envelope.openData(keysOf(a.G.ClosedKeys.root(friend)), sent), null);
    assert.equal(a.G.Envelope.openData(keysOf(friend.serverRoot), left), null);
    assert.notEqual(a.G.Envelope.openData(keysOf(friend.serverRoot), sent), null);
});

test('clocks that differ by some minutes are no problem, hours are', async (t) => {
    for (const [error, works] of [[-240, true], [240, true], [7200, false], [-7200, false]]) {
        const [w, a, b] = await two(t, 15);
        a.clockError = error;
        a.close();
        await w.run(15 * MINUTES);
        assert.equal(b.model.getClosedRate(), works ? 71 : null, `${error}`);
        if (!works) continue;
        assert.ok(age(b) >= 1);
        b.tapHeart();
        await w.run(6 * MINUTES);
        assert.equal(a.notifications.length, 1, `${error}`);
    }
});

test('a paused friend gets no pulse, a removed one nothing at all', async (t) => {
    const w = online(t, 16);
    w.near = false;
    w.drawMs = 5000;
    const [a, b, c] = circle(w, { Ana: 71, Bo: 92, Cy: 80 }, [['Ana', 'Bo'], ['Ana', 'Cy']], { url: URL });
    [a, b, c].forEach(switchOn);
    await w.run(90 * SECONDS);
    toggleSharing(a, 'Bo');
    const { room, id } = linkTo(a, 'Cy').closed;
    removeFriend(a, 'Cy');
    await w.run(70 * SECONDS);
    assert.ok(!a.storage.has(`closed-${id}`));
    a.close();
    const count = from(w, a).length;
    for (let i = 0; i < 32; i++) {
        await w.run(30 * SECONDS);
        if (i > 2) assert.deepEqual([age(b), linkTo(b).closed.rate], [null, 0]);
    }
    assert.equal(age(c), null);
    const sent = from(w, a).slice(count);
    assert.equal(sent.length, 3);
    assert.ok(sent.every((r) => r.body.mail.length === 2 && !r.body.mail.some((m) => m.startsWith(room))));
    // The taps of a paused friend still arrive
    b.tapHeart();
    await w.run(6 * MINUTES);
    assert.deepEqual(a.notifications, [PULSE('Bo')]);
});

test('the server sleeps: the run ends, nothing is lost, the next one works', async (t) => {
    const [w, a, b] = await two(t, 17);
    a.close();
    await w.run(30 * SECONDS);
    b.tapHeart();
    await w.run(20 * SECONDS);
    w.online = false;
    await w.run(5 * MINUTES);
    assert.ok(a.backgroundRuns === 1 && a.backgroundDone && a.notifications.length === 0);
    w.online = true;
    await w.run(5 * MINUTES);
    assert.deepEqual(a.notifications, [PULSE('Bo')]);
});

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
