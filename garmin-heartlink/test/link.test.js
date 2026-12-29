// Watch to watch: two simulated watches with the real watch code
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, DIRECT, world, pair, route, friendRate, countPlays, paired, bothDirect } = require('./helpers');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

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
