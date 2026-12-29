// Watch to watch: pairing and packets when somebody interferes
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world, type, openPairing, friendRate, linkTo, paired, bothDirect } = require('./helpers');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

test('recorded packets are worthless', async () => {
    const w = world(50);
    let [a, b] = await paired(w);
    await w.until(bothDirect(a, b), 2 * MINUTES);
    a.tapHeart();
    await w.run(20 * SECONDS);
    const recording = w.air.filter((x) => x.from === a && x.type === 72).map((x) => x.packet);
    assert.ok(recording.length > 50);
    const replay = (watch) => recording.filter((p) => {
        linkTo(watch).heardAt = null;
        linkTo(watch).onPacket(p);
        return linkTo(watch).heardAt !== null;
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
    const direct = linkTo(b);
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
    const { sender } = a.model.link._direct;
    const first = sender.salt;
    sender.counter = 0x7FFF - 5;
    linkTo(b).direct._peer.last = 0x7FFF - 6;
    await w.run(15 * SECONDS);
    assert.notEqual(sender.salt, first);
    assert.ok(sender.counter < 100);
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
    const make = (shows) => $.create(G.PairExchange, [shows, 5]);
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

test('the radio number goes with the proof: nobody can change it on the way', () => {
    const { G } = new Watch(world(81));
    const { $ } = require('./watch');
    for (const isChanged of [false, true]) {
        const [a, b] = [$.create(G.PairExchange, [true, 1234]), $.create(G.PairExchange, [false, 5678])];
        for (let i = 0; i < 80; i++) { b.onPacket(a.nextPacket()); a.onPacket(b.nextPacket()); }
        assert.ok(b.enter(a.code));
        for (let i = 0; i < 10; i++) {
            const packet = b.nextPacket();
            // Bytes 14 and 15 of the message are the number
            if (isChanged && packet[0] === 0x42) packet[2] ^= 1;
            a.onPacket(packet);
        }
        assert.equal(a.state, isChanged ? 1 : 2);
        if (!isChanged) {
            assert.equal(a.friendNumber, 5678);
            a.accept();
            for (let i = 0; i < 10; i++) b.onPacket(a.nextPacket());
            assert.equal(b.friendNumber, 1234);
        }
    }
});
