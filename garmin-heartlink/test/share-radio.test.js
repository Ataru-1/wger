// Several friends by radio: everybody shares with everybody, viewing is a private choice
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world, circle, view, toggleSharing, removeFriend, linkTo, rateOf, friendRate, countPlays, messageOf, overlaps, gaps } = require('./helpers');
const { $ } = require('./watch');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;
const STAR = [['Ana', 'Bo'], ['Ana', 'Cy'], ['Ana', 'Di']];

test('a ring of three: each views somebody else, and each is seen', async () => {
    const w = world(1);
    const [a, b, c] = circle(w, { Ana: 71, Bo: 92, Cy: 111 }, [['Ana', 'Bo'], ['Bo', 'Cy'], ['Cy', 'Ana']]);
    view(a, 'Bo');
    view(b, 'Cy');
    view(c, 'Ana');
    assert.ok(await w.until(() => friendRate(a) === 92 && friendRate(b) === 111 && friendRate(c) === 71, MINUTES));
    // The others are live in the list too
    assert.ok(await w.until(() => rateOf(a, 'Cy') === 111 && rateOf(b, 'Ana') === 71 && rateOf(c, 'Bo') === 92, MINUTES));
    a.swipeLeft();
    a.choose('FRIENDS');
    a.draw();
    c.hr = 118;
    a.updatedRows = 0;
    await w.run(10 * SECONDS);
    assert.equal(a.updatedRows, 1, 'only the row that has changed');
    assert.equal(a.top().view.items[1]._rate, 118);
    a.back();
    assert.equal(a.model.friendMenu, null);
    assert.deepEqual(await gaps(w, 60, [[a, 'Bo'], [b, 'Cy'], [c, 'Ana'], [a, 'Cy'], [b, 'Ana'], [c, 'Bo']]), [0, 0, 0, 0, 0, 0]);
});

test('taps: mine goes to the friend I view, any friend can reach me, two at once take turns', async () => {
    const w = world(2);
    const [a, b, c, d] = circle(w, { Ana: 71, Bo: 92, Cy: 111, Di: 60 }, STAR);
    view(a, 'Cy');
    assert.ok(await w.until(() => ['Bo', 'Cy', 'Di'].every((x) => rateOf(a, x)) && [b, c, d].every((x) => friendRate(x) === 71), 2 * MINUTES));
    const [playsA, ...plays] = [a, b, c, d].map(countPlays);
    a.tapHeart();
    await w.run(20 * SECONDS);
    assert.deepEqual(plays, [[], [71], []]);
    assert.ok(a.storage.has(`tap-${linkTo(a, 'Cy').friend.id}`));
    assert.ok(!a.storage.has(`tap-${linkTo(a, 'Bo').friend.id}`), 'Bo cannot count the taps for others');
    assert.equal(messageOf(c), null);

    b.tapHeart();
    d.tapHeart();
    const shown = [];
    for (let i = 0; i < 400; i++) {
        await w.run(100);
        if (messageOf(a) && shown[shown.length - 1] !== messageOf(a)) shown.push(messageOf(a));
        assert.equal(linkTo(a).friend.name, 'Cy');
        if (!messageOf(a)) assert.equal(friendRate(a), 111, 'Cy is on the screen all the time');
    }
    assert.deepEqual(shown.sort(), ['Bo', 'Di']);
    assert.deepEqual(playsA.sort(), [60, 92]);
    assert.equal(b.status(), 'TAP TO SEND');
    assert.deepEqual(overlaps(a), []);
});

test('pause one friend: "--" there, the others notice nothing, and it survives a restart', async () => {
    const w = world(3);
    let [a, b, c] = circle(w, { Ana: 71, Bo: 92, Cy: 111 }, [['Ana', 'Bo'], ['Ana', 'Cy']]);
    assert.ok(await w.until(() => friendRate(b) === 71 && friendRate(c) === 71 && friendRate(a) === 92, 2 * MINUTES));
    assert.equal(toggleSharing(a, 'Bo'), 'NOT SHARING');
    await w.run(5 * SECONDS);
    assert.equal(friendRate(b), null);
    assert.equal(b.status(), 'NO PULSE YET', 'looks like a sensor without a reading');
    assert.equal(friendRate(c), 71);
    assert.equal(friendRate(a), 92, 'I still see the friend');
    a.tapHeart();
    assert.equal(a.status(), 'NOT SHARING');
    const plays = [countPlays(a), countPlays(b)];
    b.tapHeart();
    await w.run(20 * SECONDS);
    assert.deepEqual(plays, [[92], []]);
    assert.equal(b.status(), 'NO PULSE YET');
    a.swipeLeft();
    a.choose('FRIENDS');
    assert.deepEqual(a.top().view.items.map((i) => [i.label, i.value]), [['Bo', 'NOT SHARING'], ['Cy', ''], ['ADD FRIEND', '']]);
    a.back();

    a.stop();
    a = new Watch(w, { storage: a.storage, properties: a.properties }).start();
    a.hr = 71;
    assert.ok(await w.until(() => friendRate(c) === 71 && friendRate(a) === 92, 2 * MINUTES));
    assert.deepEqual(await gaps(w, 20, [[c, 'Ana']]), [0]);
    assert.equal(friendRate(b), null);
    assert.equal(toggleSharing(a, 'Bo'), 'SHARING');
    assert.ok(await w.until(() => friendRate(b) === 71, 10 * SECONDS));
});

test('remove one friend: not one packet more for them, no gap for the others', async () => {
    const w = world(4);
    const [a, b, c] = circle(w, { Ana: 71, Bo: 92, Cy: 111 }, [['Ana', 'Bo'], ['Ana', 'Cy']]);
    assert.ok(await w.until(() => friendRate(b) === 71 && friendRate(c) === 71 && friendRate(a) === 92, 2 * MINUTES));
    a.tapHeart(); // a tap on its way must stop as well
    removeFriend(a, 'Bo');
    const { heardAt } = linkTo(b);
    const [lost, kept] = await gaps(w, 60, [[b, 'Ana'], [c, 'Ana']]);
    assert.ok(lost >= 44, 'Bo has only the old value, for 15 s');
    assert.equal(kept, 0);
    assert.equal(linkTo(b).heardAt, heardAt);
    assert.equal(friendRate(a), 111, 'the next friend in the list is on the screen');
});

test('nobody can read what is for somebody else, nor see how many friends there are', async () => {
    const w = world(5);
    const [a, b, c] = circle(w, { Ana: 71, Bo: 92, Cy: 111 }, [['Ana', 'Bo'], ['Ana', 'Cy']]);
    assert.ok(await w.until(() => friendRate(b) === 71 && friendRate(c) === 71 && friendRate(a) === 92, 2 * MINUTES));
    // Each packet of Ana is opened by one of them at most
    let [both, one, none] = [0, 0, 0];
    const { direct: ofB } = linkTo(b);
    const { direct: ofC } = linkTo(c);
    const opened = new Map();
    for (const [name, direct] of [['b', ofB], ['c', ofC]]) {
        const { open } = direct;
        direct.open = function (packet) {
            const message = open.call(this, packet);
            const key = packet.join();
            opened.set(key, (opened.get(key) || '') + (message === null ? '-' : name));
            return message;
        };
    }
    await w.run(MINUTES);
    for (const x of opened.values()) {
        const count = x.replace(/-/g, '').length;
        if (count > 1) both++; else if (count === 1) one++; else none++;
    }
    assert.equal(both, 0);
    // Even if Bo's watch has listened to the greeting of Cy's
    const readable = (root) => {
        const { G } = b;
        const session = $.create(G.DirectSession, [root, $.create(G.DirectSender, [c.model.link._direct.sender.salt])]);
        session.open(a.model.link._direct.sender.hello());
        return [...opened.keys()].filter((p) => session.open(p.split(',').map(Number)) !== null).length;
    };
    assert.equal(readable(linkTo(b).friend.root), 0);
    assert.ok(readable(linkTo(c).friend.root) > 20);
    assert.ok(one > 40 && none > 100, `${one} ${none}`);

    // One counter, one hello in eight, all the same with one friend and with eight
    const pattern = async (friends) => {
        const other = world(6);
        const names = Array.from({ length: friends }, (_, i) => `F${i}`);
        const [x] = circle(other, Object.fromEntries([['Ana', 71], ...names.map((n) => [n, 80])]), names.map((n) => ['Ana', n]));
        await other.run(40 * SECONDS);
        const packets = other.air.filter((p) => p.from === x).map((p) => p.packet);
        const from = packets.findIndex((p, i) => p[0] === 0x80 && i > 0);
        const data = packets.filter((p) => p[0] < 0x80).map((p) => p[0] * 256 + p[1]);
        assert.ok(data.every((n, i) => i === 0 || n >= data[i - 1]));
        return packets.slice(from, from + 64).map((p) => (p[0] === 0x80 ? 'h' : '.')).join('');
    };
    assert.equal(await pattern(1), await pattern(8));
});

test('fewer radio channels: with one to listen the friends take turns', async () => {
    const w = world(7);
    const [a, b, c] = circle(w, { Ana: 71, Bo: 92, Cy: 111 }, [['Ana', 'Bo'], ['Ana', 'Cy'], ['Bo', 'Cy']], {});
    for (const x of [a, b, c]) x.maxChannels = 2;
    view(a, 'Bo');
    view(b, 'Cy');
    view(c, 'Ana');
    assert.ok(await w.until(() => friendRate(a) === 92 && friendRate(b) === 111 && friendRate(c) === 71, 3 * MINUTES));
    const plays = countPlays(a);
    c.tapHeart(); // from a friend that Ana does not view
    await w.run(40 * SECONDS);
    assert.deepEqual(plays, [111]);
});
