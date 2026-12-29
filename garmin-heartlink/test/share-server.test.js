// Several friends over the real server.py, and server and radio mixed
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { DIRECT, PHONE, URL, world, circle, view, toggleSharing, removeFriend, linkTo, route, rateOf, friendRate, countPlays, openPairing, online, idOf, requestsOf } = require('./helpers');
const { $ } = require('./watch');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

test('a ring over the server, with taps, pause and removal', async (t) => {
    const w = online(t, 1);
    w.near = false;
    const [a, b, c] = circle(w, { Ana: 71, Bo: 92, Cy: 111 }, [['Ana', 'Bo'], ['Bo', 'Cy'], ['Cy', 'Ana']], { url: URL });
    view(a, 'Bo');
    view(b, 'Cy');
    view(c, 'Ana');
    assert.ok(await w.until(() => friendRate(a) === 92 && friendRate(b) === 111 && friendRate(c) === 71, MINUTES));
    assert.ok(await w.until(() => rateOf(a, 'Cy') === 111 && rateOf(b, 'Ana') === 71 && rateOf(c, 'Bo') === 92, MINUTES));
    const plays = [a, b, c].map(countPlays);
    c.tapHeart(); // Ana views Bo
    b.tapHeart(); // Cy views Ana
    await w.run(20 * SECONDS);
    assert.deepEqual(plays, [[111], [], [92]]);
    assert.equal(linkTo(a).friend.name, 'Bo');

    toggleSharing(a, 'Cy');
    await w.run(8 * SECONDS);
    assert.equal(rateOf(c, 'Ana'), null);
    assert.equal(rateOf(b, 'Ana'), 71);
    assert.equal(rateOf(a, 'Cy'), 111);
    assert.ok(requestsOf(w, a).every((r) => r.mail.length === 2), 'the server sees no difference either');

    const { room } = linkTo(a, 'Cy').friend;
    const before = requestsOf(w, a).length;
    removeFriend(a, 'Cy');
    await w.run(MINUTES);
    const after = requestsOf(w, a).slice(before);
    assert.ok(after.length > 10);
    assert.ok(after.every((r) => r.mail.length === 2 && !r.mail.some((x) => x.startsWith(room))));
    assert.equal(linkTo(c, 'Ana').isKnown, false);
    assert.equal(rateOf(b, 'Ana'), 71);
});

test('no friend and no server can open what is for another friend', async (t) => {
    const w = online(t, 2);
    w.near = false;
    const [a, b, c] = circle(w, { Ana: 71, Bo: 92, Cy: 111 }, [['Ana', 'Bo'], ['Ana', 'Cy']], { url: URL });
    assert.ok(await w.until(() => friendRate(b) === 71 && friendRate(c) === 71, MINUTES));
    const { room } = linkTo(c).friend;
    // The keys of Bo do not open what Ana left for Cy
    const forCy = requestsOf(w, a).map((r) => r.mail.find((x) => x.startsWith(room)).slice(32));
    const readable = (root) => forCy.filter((x) => b.G.Envelope.open($.create(b.G.EnvelopeKeys, [root, idOf(a)]), x) !== null).length;
    assert.equal(readable(linkTo(b).friend.serverRoot), 0);
    assert.equal(readable(linkTo(c).friend.serverRoot), forCy.length);
    // Nor does the watch take it if the server mixes them up
    w.answer = (watch, data) => {
        const last = requestsOf(w, a).pop().mail.find((x) => x.startsWith(room));
        return watch === b ? { mail: [`${idOf(a)}00${last.slice(32)}`, null] } : data;
    };
    await w.run(16 * SECONDS);
    assert.equal(friendRate(b), null);
    assert.equal(friendRate(c), 71);
});

test('the number of messages hides one friend among two, three among four', async (t) => {
    for (const [friends, size] of [[1, 2], [2, 2], [3, 4], [4, 4], [5, 4]]) {
        const w = online(t, 10 + friends);
        const names = Array.from({ length: friends }, (_, i) => `F${i}`);
        const [a] = circle(w, Object.fromEntries([['Ana', 71], ...names.map((n) => [n, 80])]), names.map((n) => ['Ana', n]), { url: URL });
        w.near = false;
        await w.run(20 * SECONDS);
        const requests = requestsOf(w, a);
        assert.ok(requests.length > 5 && requests.every((r) => r.mail.length === size), `${friends}`);
        const rooms = new Set(requests.flatMap((r) => r.mail.map((x) => x.slice(0, 32))));
        assert.equal(rooms.size, friends > 4 ? 8 : size, 'the rooms of nobody stay the same');
    }
});

test('one friend near, one far: both ways at once', async (t) => {
    const w = online(t, 4);
    const [a, b, c] = circle(w, { Ana: 71, Bo: 92, Cy: 111 }, [['Ana', 'Bo'], ['Ana', 'Cy']], { url: URL });
    w.canHear = (x, y) => x !== c && y !== c;
    view(a, 'Cy');
    assert.ok(await w.until(() => route(a) === PHONE && route(a, 'Bo') === DIRECT && friendRate(c) === 71 && friendRate(b) === 71, MINUTES));
    const [playsA, playsB, playsC] = [a, b, c].map(countPlays);
    b.tapHeart();
    c.tapHeart();
    a.tapHeart();
    await w.run(40 * SECONDS);
    assert.deepEqual([playsA.sort(), playsB, playsC], [[111, 92], [], [71]]);
    // They change places
    w.canHear = (x, y) => x !== b && y !== b;
    let missing = 0;
    for (let i = 0; i < 90; i++) {
        await w.run(SECONDS);
        if ([rateOf(a, 'Bo'), rateOf(a, 'Cy'), friendRate(b), friendRate(c)].includes(null)) missing++;
    }
    assert.equal(route(a), DIRECT);
    assert.equal(route(a, 'Bo'), PHONE);
    assert.ok(missing <= 3, `${missing} seconds without a pulse`);
});

test('while I pair with somebody the others still see me over the server', async (t) => {
    const w = online(t, 5);
    const [a, b] = circle(w, { Ana: 71, Bo: 92 }, [['Ana', 'Bo']], { url: URL });
    assert.ok(await w.until(() => route(b) === DIRECT && friendRate(b) === 71, MINUTES));
    openPairing(a, 'SHOW CODE');
    a.hr = 75;
    assert.ok(await w.until(() => route(b) === PHONE && friendRate(b) === 75, MINUTES));
});

test('nobody else is there: the phone is asked less often', async (t) => {
    const w = online(t, 6);
    const [a, b] = circle(w, { Ana: 71, Bo: 92 }, [['Ana', 'Bo']], { url: URL });
    b.stop();
    await w.run(90 * SECONDS);
    const before = requestsOf(w, a).length;
    await w.run(MINUTES);
    assert.ok(requestsOf(w, a).length - before <= 7);
});
