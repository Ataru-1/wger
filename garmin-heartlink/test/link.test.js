// Two simulated watches with the real watch code (and the real server where one is used)
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, Relay, DIRECT, PHONE, URL, world, type, openPairing, pair, route, friendRate, countPlays } = require('./helpers');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

async function paired(w, options = {}) {
    const a = new Watch(w, { properties: { myName: 'Ana', serverUrl: options.url || '' } }).start();
    const b = new Watch(w, { properties: { myName: 'Bo', serverUrl: options.url || '' } }).start();
    a.hr = 71;
    b.hr = 92;
    await pair(w, a, b);
    return [a, b];
}

const bothDirect = (a, b) => () => route(a) === DIRECT && route(b) === DIRECT;

test('pair, see each other, tap: all without phone', async () => {
    for (let seed = 1; seed <= 10; seed++) {
        const w = world(seed);
        const [a, b] = await paired(w);
        a.phone = b.phone = false;
        assert.ok(await w.until(bothDirect(a, b), 2 * MINUTES), `connected, seed ${seed}`);
        assert.ok(await w.until(() => friendRate(a) === 92 && friendRate(b) === 71, 10 * SECONDS));
        assert.ok(await w.until(() => a.model.link.friendName === 'Bo' && b.model.link.friendName === 'Ana', 40 * SECONDS), 'names');
        const plays = countPlays(b);
        a.tapHeart();
        assert.ok(await w.until(() => a.status() === 'FRIEND FELT IT', 10 * SECONDS));
        await w.run(20 * SECONDS);
        assert.deepEqual(plays, [71]);
        assert.equal(a.requests + b.requests, 0, 'no web request without a server address');
    }
});

test('a friend is saved for good, with a restart of either watch', async () => {
    const w = world(20);
    let [a, b] = await paired(w);
    await w.until(() => a.model.link.friendName === 'Bo', MINUTES);
    a.stop();
    assert.equal(route(a), DIRECT);
    await w.run(20 * SECONDS);
    assert.equal(friendRate(b), null, 'a rate older than 15 s is not shown');
    assert.equal(b.status(), 'FRIEND LOST');
    a = new Watch(w, { storage: a.storage, properties: a.properties }).start();
    a.hr = 66;
    assert.equal(a.model.link.friendName, 'Bo');
    assert.ok(await w.until(() => friendRate(b) === 66 && friendRate(a) === 92, 3 * MINUTES));
    const plays = countPlays(b);
    a.tapHeart();
    await w.run(20 * SECONDS);
    a.tapHeart();
    await w.run(20 * SECONDS);
    assert.deepEqual(plays, [66, 66], 'taps after a restart count as new');
});

test('with every third packet lost each tap still arrives exactly once', async () => {
    const w = world(30);
    const [a, b] = await paired(w);
    await w.until(bothDirect(a, b), 2 * MINUTES);
    w.loss = 0.33;
    const plays = [countPlays(a), countPlays(b)];
    for (let i = 0; i < 20; i++) {
        a.tapHeart();
        b.tapHeart();
        await w.run(15 * SECONDS);
    }
    assert.deepEqual(plays.map((p) => p.length), [20, 20]);
});

test('both transmit at the same instant: deaf at first, solved by itself', async () => {
    const w = world(35);
    const [a, b] = await paired(w);
    const senders = w.channels.filter((c) => c.transmits && c.config.deviceType === 72);
    assert.equal(senders.length, 2);
    w.channels.forEach((c) => { c.synced = null; c.heard = 0; });
    a.model.link._direct.heardAt = null;
    b.model.link._direct.heardAt = null;
    await w.run(SECONDS); // both are open now
    senders[1].next = senders[0].next;
    a.model.link._direct.heardAt = null;
    b.model.link._direct.heardAt = null;
    await w.run(5 * SECONDS);
    assert.ok(!bothDirect(a, b)(), 'they really are deaf');
    assert.ok(await w.until(bothDirect(a, b), 35 * SECONDS));
});

test('out of range and back', async () => {
    const w = world(40);
    const [a, b] = await paired(w);
    await w.until(bothDirect(a, b), 2 * MINUTES);
    w.near = false;
    await w.run(16 * SECONDS + 5 * MINUTES);
    assert.equal(friendRate(a), null);
    a.tapHeart();
    assert.equal(a.status(), 'FRIEND LOST', 'no way to send, and it says so');
    w.near = true;
    assert.ok(await w.until(bothDirect(a, b), 3 * MINUTES));
});

test('recorded packets are worthless', async () => {
    const w = world(50);
    let [a, b] = await paired(w);
    await w.until(bothDirect(a, b), 2 * MINUTES);
    a.tapHeart();
    await w.run(20 * SECONDS);
    const recording = w.air.filter((x) => x.from === a && x.type === 72).map((x) => x.packet);
    assert.ok(recording.length > 50);
    const replay = (watch) => recording.filter((p) => {
        watch.model.link._direct.heardAt = null;
        watch.model.link._direct.onPacket(p);
        return watch.model.link._direct.heardAt !== null;
    }).length;
    assert.equal(replay(b), 0, 'in the same session');
    assert.equal(replay(a), 0, 'sent back to where it came from');
    a.stop();
    a = new Watch(w, { storage: a.storage, properties: a.properties }).start();
    await w.until(() => friendRate(b) !== null, 3 * MINUTES);
    assert.equal(replay(b), 0, 'after a restart of the sender');
    b.stop();
    b = new Watch(w, { storage: b.storage, properties: b.properties }).start();
    assert.equal(replay(b), 0, 'after a restart of the receiver');
    assert.ok(await w.until(bothDirect(a, b), 3 * MINUTES), 'and the replay does no lasting harm');
});

test('changed packets are refused, and nothing readable is on the air', async () => {
    const w = world(60);
    const [a, b] = await paired(w);
    await w.until(bothDirect(a, b), 2 * MINUTES);
    a.stop();
    const packet = w.air.filter((x) => x.from === a && x.type === 72 && x.packet[0] < 128).pop().packet;
    const direct = b.model.link._direct;
    for (let bit = 0; bit < 64; bit++) {
        const changed = packet.map((x, i) => (i === bit >> 3 ? x ^ (1 << (bit & 7)) : x));
        direct.heardAt = null;
        direct.onPacket(changed);
        assert.equal(direct.heardAt, null, `bit ${bit}`);
    }
    // The rate did not change, the packets must not show that
    const payloads = w.air.filter((x) => x.type === 72 && x.packet[0] < 128).map((x) => x.packet.slice(2).join());
    assert.equal(new Set(payloads).size, payloads.length);
});

test('the counter runs out: a new key, no interruption', async () => {
    const w = world(65);
    const [a, b] = await paired(w);
    await w.until(bothDirect(a, b), 2 * MINUTES);
    const session = a.model.link._direct._session;
    const first = session._salt;
    session._counter = 0x7FFF - 5;
    b.model.link._direct._session._peer.last = 0x7FFF - 6;
    await w.run(15 * SECONDS);
    assert.notEqual(session._salt, first);
    assert.ok(session._counter < 100);
    assert.equal(friendRate(b), 71);
    assert.equal(friendRate(a), 92);
});

test('wrong code three times, and nobody is saved', async () => {
    const w = world(70);
    const a = new Watch(w).start();
    const b = new Watch(w).start();
    const shows = openPairing(a, 'SHOW CODE');
    const enters = openPairing(b, 'ENTER CODE');
    assert.ok(await w.until(() => shows.state === 1 && enters.state === 1, 2 * MINUTES));
    const wrong = shows.code === '111111' ? '222222' : '111111';
    type(b, wrong);
    type(b, wrong);
    assert.equal(enters.state, 1);
    type(b, wrong);
    assert.equal(enters.state, 4);
    assert.equal(enters.enter(shows.code), false, 'no fourth try');
    await w.run(4 * MINUTES);
    assert.equal(shows.state, 4, 'expired');
    assert.ok(!a.storage.has('friends') && !b.storage.has('friends'));
    b.back();
    assert.equal(b.status(), 'ADD A FRIEND');
});

test('without the last yes nothing is saved, and leaving frees the radio', async () => {
    const w = world(75);
    const a = new Watch(w).start();
    const b = new Watch(w).start();
    const shows = openPairing(a, 'SHOW CODE');
    const enters = openPairing(b, 'ENTER CODE');
    await w.until(() => shows.state === 1 && enters.state === 1, 2 * MINUTES);
    type(b, shows.code);
    await w.until(() => shows.state === 2, MINUTES);
    a.tap(100, 280); // NO
    assert.equal(w.channels.filter((c) => c.watch === a).length, 0);
    await w.run(4 * MINUTES);
    assert.equal(enters.state, 4);
    assert.ok(!a.storage.has('friends') && !b.storage.has('friends'));
});

test('a device between the two watches cannot make the codes equal', () => {
    const { G } = new Watch(world(80));
    const { $ } = require('./watch');
    const make = (shows) => $.create(G.PairExchange, [shows]);
    const talk = (x, y) => { for (let i = 0; i < 80; i++) { y.onPacket(x.nextPacket()); x.onPacket(y.nextPacket()); } };
    const [a, b, evilToA, evilToB] = [make(true), make(false), make(false), make(true)];
    talk(a, evilToA);
    talk(evilToB, b);
    assert.equal(a.state, 1);
    assert.equal(b.state, 1);
    assert.notEqual(a.code, b.code);
    assert.equal(b.enter(a.code), false);

    // It cannot change its mind after it has seen the other key either
    const [honest, liar] = [make(false), make(true)];
    for (let i = 0; i < 30; i++) { honest.onPacket(liar.nextPacket()); }
    liar._nonce = make(true)._nonce;
    talk(liar, honest);
    assert.equal(honest.state, 4);
});

test('remove a friend: the key is gone and sharing stops both ways', async () => {
    const w = world(85);
    const [a, b] = await paired(w);
    await w.until(bothDirect(a, b), 2 * MINUTES);
    await w.until(() => a.model.link.friendName === 'Bo', MINUTES);
    const { room } = JSON.parse(a.storage.get('friends'))[0];
    a.swipeLeft();
    a.choose('FRIENDS');
    a.choose('Bo');
    a.choose('REMOVE');
    assert.equal(a.top().view.items[0].label, 'KEEP', 'the harmless choice is first');
    a.choose('REMOVE');
    assert.equal(a.views.length, 1);
    assert.ok(![...a.storage.values()].join().includes(room));
    await w.run(20 * SECONDS);
    assert.equal(a.status(), 'ADD A FRIEND');
    assert.equal(friendRate(b), null);
    assert.equal(w.channels.filter((c) => c.watch === a).length, 0);
});

test('one friend at a time, and none by accident', async () => {
    const w = world(90);
    const [a, b] = await paired(w);
    await w.until(() => a.model.link.friendName === 'Bo', 2 * MINUTES);
    const c = new Watch(w, { properties: { myName: 'Cy' } }).start();
    c.hr = 111;
    await pair(w, a, c);
    assert.ok(await w.until(() => friendRate(a) === 111, 3 * MINUTES));
    await w.run(16 * SECONDS);
    assert.equal(friendRate(b), null);
    await w.until(() => a.model.link.friendName === 'Cy', MINUTES);
    a.swipeLeft();
    a.choose('FRIENDS');
    a.choose('Cy');
    a.choose('REMOVE');
    a.choose('REMOVE');
    await w.run(MINUTES);
    assert.equal(a.status(), 'PICK A FRIEND');
    assert.equal(friendRate(b), null, 'does not go to the next friend by itself');
    a.tapHeart();
    a.choose('Bo');
    a.choose('SHARE NOW');
    assert.ok(await w.until(() => friendRate(a) === 92 && friendRate(b) === 71, 3 * MINUTES));
});

test('a watch without a free ANT channel says so and goes on', async () => {
    const w = world(95);
    const code = 'k7m2p9xw4tq8rb5nh3cd';
    const a = new Watch(w, { ant: false, properties: { pairCode: code } }).start();
    await w.run(MINUTES);
    assert.equal(a.status(), 'NO RADIO');
    const b = new Watch(w, { properties: { pairCode: 'short' } }).start();
    await w.run(SECONDS);
    assert.equal(b.status(), 'CHECK CODE');
});

test('with a server', async (t) => {
    const relay = new Relay();
    t.after(() => relay.stop());

    await t.test('no ANT at all: shared code and phone', async () => {
        const w = world(100, { relay });
        const properties = { serverUrl: `${URL}/`, pairCode: 'k7m2p9xw4tq8rb5nh3cd' };
        const a = new Watch(w, { ant: false, properties: { ...properties, myName: 'Ana' } }).start();
        const b = new Watch(w, { ant: false, properties: { ...properties, myName: 'Bo' } }).start();
        b.hr = 88;
        assert.ok(await w.until(() => route(a) === PHONE && friendRate(a) === 88, MINUTES));
        assert.equal(a.model.link.friendName, 'Bo');
        const plays = countPlays(b);
        a.tapHeart();
        assert.ok(await w.until(() => a.status() === 'FRIEND FELT IT', 20 * SECONDS));
        await w.run(MINUTES);
        assert.equal(plays.length, 1);
        a.phone = false;
        await w.run(20 * SECONDS);
        assert.equal(a.status(), 'NO PHONE');
        assert.ok(relay.seen.every((body) => body.code !== properties.pairCode), 'the server never gets the shared code');
    });

    await t.test('from near to far and back: taps once, no gap in the friend rate', async () => {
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
        assert.ok(relay.seen.every((body) => !JSON.stringify(body).includes(stored.root)), 'the server never gets the radio key');
        assert.ok(relay.seen.some((body) => body.code === stored.room));
    });

    await t.test('radio that delivers late: the same tap by both routes plays once', async () => {
        const w = world(120, { relay });
        w.time = 2e6;
        const [a, b] = await paired(w, { url: URL });
        await w.until(bothDirect(a, b), 2 * MINUTES);
        const plays = countPlays(b);
        const direct = b.model.link._direct;
        const onPacket = direct._session.open;
        // Taps get through by radio only 10 seconds late
        let hold = 0;
        direct._session.open = function (p) {
            const m = onPacket.call(this, p);
            if (m !== null && m >> 22 === 1) { hold = hold || w.time; if (w.time - hold < 10000) return null; }
            return m;
        };
        a.tapHeart();
        await w.run(40 * SECONDS);
        assert.equal(plays.length, 1);
        assert.ok(b.model.link._ack !== null, 'it did arrive through the server');
        assert.ok(hold > 0, 'and by radio');
    });
});
