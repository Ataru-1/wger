// Each friend has a heart color of their own
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world, pair, befriend, circle, removeFriend } = require('./helpers');
const { $ } = require('./watch');

const saved = (a) => JSON.parse(a.storage.get('friends')).map((f) => f.color);
const add = (a, i) => a.G.Friends.add($.Bytes.from(Buffer.alloc(32, i + 1)), i + 1);
const paints = (a, color) => a.draw().some((d) => d[0] === 'rect' && d[5] === color);

test('eight friends: all different, at random, the same after a restart', () => {
    const orders = new Set();
    for (let seed = 1; seed <= 20; seed++) {
        const a = new Watch(world(seed)).start();
        for (let i = 0; i < 8; i++) add(a, i);
        assert.deepEqual([...saved(a)].sort(), [0, 1, 2, 3, 4, 5, 6, 7]);
        orders.add(saved(a).join());
        a.stop();
        const again = new Watch(world(seed + 100), { storage: a.storage }).start();
        assert.deepEqual(again.model.link.friends.map((f) => f.friend.color), saved(a));
    }
    assert.ok(orders.size > 15);
});

test('removing a friend frees the color, nobody else changes', () => {
    const a = new Watch(world(3)).start();
    for (let i = 0; i < 8; i++) add(a, i);
    const before = saved(a);
    a.model.removeFriend(a.model.link.friends.length ? a.model.link.friends[2].friend.id : JSON.parse(a.storage.get('friends'))[2].id);
    assert.deepEqual(saved(a), before.filter((_, i) => i !== 2));
    add(a, 20);
    assert.deepEqual(saved(a), [...before.filter((_, i) => i !== 2), before[2]]);
});

test('friends saved before there were colors, damaged or double ones, and the shared code', () => {
    const properties = { pairCode: 'k7m2p9xw4tq8rb5nh3cd' };
    const a = new Watch(world(4), { properties }).start();
    const keys = { root: '00'.repeat(32), serverRoot: '00'.repeat(32), number: 1, paused: false };
    a.storage.set('friends', JSON.stringify([{}, { color: 5 }, { color: 5 }, { color: 99 }].map((c, i) => ({ ...keys, ...c, id: `f${i}`, name: 'Sam', room: `${i}abcdef0`.repeat(4) }))));
    a.model.link.refresh();
    const colors = a.model.link.friends.map((f) => f.friend.color);
    assert.equal(colors.length, 5);
    assert.equal(new Set(colors).size, 5);
    assert.equal(colors[1], 5);
    a.model.link.refresh();
    assert.deepEqual(a.model.link.friends.map((f) => f.friend.color), colors);
    a.stop();
    const again = new Watch(world(5), { properties, storage: a.storage }).start();
    assert.deepEqual(again.model.link.friends.map((f) => f.friend.color), colors);
});

test('no color looks like mine or like the heart without a pulse, and all differ', () => {
    const { Palette } = new Watch(world(5)).G;
    const rgb = (c) => [c >> 16 & 255, c >> 8 & 255, c & 255];
    const far = (a, b) => Math.hypot(...rgb(a).map((x, i) => x - rgb(b)[i]));
    const bodies = Palette.FRIENDS.map((c) => c[1]);
    assert.equal(bodies.length, 8);
    bodies.forEach((c, i) => {
        assert.ok(far(c, Palette.MINE[1]) > 80 && far(c, Palette.NOBODY[1]) > 80);
        const [r, g, b] = rgb(c);
        assert.ok(!(r > 180 && g < 100 && b < 140), 'red');
        for (const other of bodies.slice(0, i)) assert.ok(far(c, other) > 60);
    });
});

test('the color is on every screen that shows this friend', async () => {
    const w = world(6);
    const a = new Watch(w).start();
    befriend(a, [['Sam', 84, { color: 3 }], ['Alex', 97, { color: 6 }]]);
    a.hr = 70;
    const [sam, alex] = a.G.Palette.FRIENDS.filter((_, i) => i === 3 || i === 6).map((c) => c[1]);
    await w.run(1000);
    assert.ok(paints(a, sam) && !paints(a, alex), 'small line');
    a.model.setFeel(1);
    assert.ok(paints(a, sam), 'big');
    a.swipeUp();
    assert.ok(paints(a, sam), 'both');
    a.swipeLeft();
    a.choose('FRIENDS');
    assert.ok(paints(a, sam) && paints(a, alex), 'list');
    a.back();
    const announce = () => a.model.announce($.create(a.G.Pulse, [a.model.link.friends[1], 97, []]), a.now());
    announce();
    assert.ok(paints(a, alex), 'message');
    a.model.closeMessage();
    a.model.startRun();
    assert.ok(paints(a, sam), 'run');
    announce();
    assert.ok(paints(a, sam) === true && paints(a, alex), 'message in a run');
});

test('a color stays on my watch', async () => {
    const sent = [];
    for (const color of [1, 2]) {
        const w = world(7);
        const [a] = circle(w, { Ana: 70, Bo: 80 }, [['Ana', 'Bo']]);
        a.model.link.friends[0].friend.color = color;
        await w.run(9000);
        sent.push(JSON.stringify(w.air.map((p) => p.packet)));
    }
    assert.equal(sent[0], sent[1]);
    const w = world(8);
    const a = new Watch(w).start();
    const b = new Watch(w).start();
    await pair(w, a, b);
    assert.equal(saved(a).length, 1);
    assert.ok(saved(a)[0] >= 0);
    removeFriend(a, 'FRIEND');
    assert.deepEqual(saved(a), []);
});
