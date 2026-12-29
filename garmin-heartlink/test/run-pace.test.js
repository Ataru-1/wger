// The run screen: pace, distance, time, and the friend's pace
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world, befriend, circle, linkTo, toggleSharing, online, requestsOf, URL } = require('./helpers');
const { $ } = require('./watch');

const SECONDS = 1000;

//! All texts on the screen with their place, without the letters themselves
function written(a) {
    const { Pixel } = a.G;
    const { writeAt, widthOf } = Pixel;
    const out = [];
    Pixel.writeAt = function (dc, left, top, cell, text, color) {
        out.push({ text, cell, color, left, top, right: left + widthOf.call(Pixel, text, cell), bottom: top + 7 * cell });
        return writeAt.call(Pixel, dc, left, top, cell, text, color);
    };
    a.draw();
    Pixel.writeAt = writeAt;
    return out;
}
const mine = (a) => a.G.Texts.pace(a.model.run.getPace(), 5);
const paceOf = (a, name) => linkTo(a, name).getPace();
const has = (a, text) => written(a).some((t) => t.text === text);

function setPace(a, seconds) {
    const link = a.model.link.viewed;
    link._pace = seconds;
    Object.defineProperty(link, '_paceAt', { configurable: true, get: () => a.now(), set() {} });
}

async function running(options = {}, friends = []) {
    const w = world(9);
    const a = new Watch(w, options).start();
    befriend(a, friends);
    a.model.startRun();
    a.speed = 2.7;
    a.recording.distance = $.flt(5230);
    await w.run(9 * SECONDS);
    return [w, a];
}

test('both paces follow the pace setting of this watch, distance its own', async () => {
    const [, a] = await running({}, [['Sam', 128]]);
    setPace(a, 765);
    for (const [paceUnits, distanceUnits, digits, his, unit, distance] of [[0, 0, '6:10', '12:45', '/KM', '5.23 KM'], [1, 0, '9:55', '20:30', '/MI', '5.23 KM'], [0, 1, '6:10', '12:45', '/KM', '3.25 MI']]) {
        Object.assign(a, { paceUnits, distanceUnits });
        for (const text of [digits, his, unit, distance]) assert.ok(has(a, text), text);
    }
});

test('smooth: noise moves the pace by a few seconds, a new speed arrives within 8', async () => {
    const [w, a] = await running();
    const seen = new Set();
    for (let i = 0; i < 40; i++) {
        a.speed = i % 2 ? 2.2 : 3.2; // 5:13 and 7:35
        if (i === 20) a.speed = 0; // one bad value
        await w.run(SECONDS);
        if (i >= 8) seen.add(a.model.run.getPace());
    }
    assert.ok([...seen].every((s) => s >= 345 && s <= 390), [...seen].join());
    a.speed = 4;
    await w.run(4 * SECONDS);
    assert.notEqual(mine(a), '4:10');
    await w.run(5 * SECONDS);
    assert.equal(mine(a), '4:10');
});

test('no pace when standing, very slow, too fast or without GPS, and none is left over', async () => {
    for (const speed of [0, 0.8, null]) {
        const [w, a] = await running();
        assert.equal(mine(a), '6:10');
        a.speed = speed;
        await w.run(2100);
        assert.equal(mine(a), '--', String(speed));
        a.speed = 5;
        await w.run(3100);
        assert.equal(mine(a), '3:20', 'only from new values');
    }
    const [w, a] = await running();
    a.speed = 1000 / 1190;
    await w.run(9 * SECONDS);
    assert.equal(mine(a), '19:50');
    a.speed = 40;
    await w.run(9 * SECONDS);
    assert.equal(mine(a), '--');
});

test('pause: no pace, the average in the menu, then a fresh start', async () => {
    const [w, a] = await running();
    a.recording.time = 1934000;
    a.key();
    assert.equal(a.recording.on, false);
    assert.equal(mine(a), '--');
    assert.equal(a.top().view.items[1].value, 'AVG 6:10/KM');
    await w.run(1100);
    a.pop(); // the watch closes the menu by itself
    assert.equal(mine(a), '--');
    assert.ok(has(a, 'PAUSED'));
    a.key();
    a.choose('GO ON');
    assert.ok(!has(a, 'PAUSED'));
    a.speed = 5;
    await w.run(4 * SECONDS);
    assert.equal(mine(a), '3:20');
    a.recording.distance = $.flt(40);
    a.key();
    assert.equal(a.top().view.items[1].value, '');
    a.choose('SAVE RUN');
    a.model.startRun();
    assert.equal(mine(a), '--', 'nothing from the last run');
});

test('pace goes on under a menu and a message', async () => {
    const [w, a] = await running({}, [['Sam', 128]]);
    a.swipeLeft();
    a.speed = 4;
    await w.run(9 * SECONDS);
    assert.equal(mine(a), '4:10');
    const sam = a.model.link.friends[0];
    sam.pulse = $.create(a.G.Pulse, [sam, 128, []]);
    await w.run(2 * SECONDS);
    assert.ok(a.model.message);
    a.speed = 5;
    await w.run(9 * SECONDS);
    assert.equal(mine(a), '3:20');
});

test('without a friend the numbers are large, and only useful messages stay', async () => {
    const [w, a] = await running();
    a.hr = 143;
    await w.run(SECONDS);
    const size = (view, text) => written(view).find((t) => t.text === text).cell;
    assert.ok(size(a, '143') >= 12 && size(a, '6:10') >= 6);
    assert.ok(!has(a, 'ADD A FRIEND'));
    a.tapHeart();
    assert.equal(a.views.length, 1);
    const [w2, b] = await running({}, [['Sam', null]]);
    b.hr = 143;
    await w2.run(SECONDS);
    assert.ok(size(b, '143') >= 12 && has(b, 'Sam --'));
    const [, c] = await running({}, [['Sam', 128]]);
    assert.ok(!has(c, 'TAP TO SEND'));
    c.back();
    assert.ok(has(c, 'STOP RUN FIRST'));
});

test('longest values: on the round screen, nothing over another, each pace over its heart', async () => {
    for (const width of [390, 454]) {
        for (const friends of [[], [['Maximilian', 208]], [['Maximilian', null]]]) {
            for (const [speed, his] of [[2.7, 370], [1000 / 765, 765], [1000 / 1195, 1200], [null, null]]) {
                for (const [meters, miles] of [[null, 0], [42200, 0], [67900, 1]]) {
                    for (const time of [1934000, 5525000, 36754000]) {
                        const [w, a] = await running({ width }, friends);
                        Object.assign(a, { hr: 208, speed, distanceUnits: miles, paceUnits: miles });
                        a.recording.distance = meters === null ? null : $.flt(meters);
                        Object.defineProperty(a.recording, 'time', { get: () => time });
                        if (friends.length) setPace(a, his);
                        await w.run(9 * SECONDS);
                        const isTogether = friends.length > 0 && (friends[0][1] !== null || his !== null);
                        for (const shows of isTogether && friends[0][1] ? ['run', 'message'] : ['run']) {
                            const sam = a.model.link.friends[0];
                            if (shows === 'message') {
                                sam.pulse = $.create(a.G.Pulse, [sam, 208, []]);
                                await w.run(SECONDS);
                                assert.ok(a.model.message);
                            }
                            a.model.myBeat.frame = a.model.friendBeat.frame = 2;
                            const name = `${width} ${friends} ${speed} ${meters} ${shows}`;
                            const all = written(a);
                            const box = [92, 204].map((y) => (y * width) / 390);
                            // The message covers the names
                            const words = all.filter((t) => t.text.length && !(shows === 'message' && /^(ME|MAXIMILIAN|MAXIMIL\.)$/i.test(t.text) && t.top > (170 * width) / 390 && t.bottom < box[1]));
                            for (const t of words) {
                                for (const x of [t.left, t.right]) for (const y of [t.top, t.bottom]) assert.ok(Math.hypot(x - width / 2, y - width / 2) <= width / 2, `${name}: ${t.text}`);
                                for (const o of words) assert.ok(t === o || t.left >= o.right || o.left >= t.right || t.top >= o.bottom || o.top >= t.bottom, `${name}: ${t.text} ${o.text}`);
                            }
                            if (shows === 'message') {
                                const kept = words.filter((t) => /\d|--/.test(t.text));
                                assert.equal(kept.length, 4, name);
                                for (const t of kept) assert.ok(t.bottom <= box[0] + 1 || t.top >= box[1] - 1, `${name}: covered ${t.text}`);
                            } else if (isTogether) {
                                // The beating hearts and their sparks begin at 107
                                const line = words.filter((t) => t.top > width * 0.19 && t.bottom <= (107 * width) / 390);
                                assert.equal(line.length, speed ? 4 : 2, name);
                                assert.equal(new Set(line.map((t) => t.bottom)).size, 1);
                                [108, 282].forEach((x, i) => {
                                    const half = line.slice((i * line.length) / 2, ((i + 1) * line.length) / 2);
                                    assert.ok(Math.abs((half[0].left + half[half.length - 1].right) / 2 - (x * width) / 390) < 3, name);
                                });
                            }
                        }
                    }
                }
            }
        }
    }
});

//! Ana runs with Bo, Cy is paused. Returns what is left to check for one way of sending.
async function together(w, url) {
    const [ana, bo, cy] = circle(w, { Ana: 100, Bo: 95, Cy: 70 }, [['Ana', 'Bo'], ['Ana', 'Cy']], { url });
    await w.run(40 * SECONDS);
    assert.equal(paceOf(bo, 'Ana'), null, 'no pace without a run');
    ana.speed = 2.7;
    await w.run(20 * SECONDS);
    assert.equal(paceOf(bo, 'Ana'), null, 'moving, but no run');
    ana.model.startRun();
    await w.run(25 * SECONDS);
    assert.equal(paceOf(bo, 'Ana'), 370);
    assert.equal(paceOf(cy, 'Ana'), 370);
    assert.equal(paceOf(ana, 'Bo'), null);
    assert.equal(toggleSharing(ana, 'Cy'), 'NOT SHARING');
    ana.back();
    await w.run(20 * SECONDS);
    assert.equal(paceOf(cy, 'Ana'), null);
    assert.equal(linkTo(cy, 'Ana').getRate(), null);
    assert.equal(paceOf(bo, 'Ana'), 370);
    ana.key();
    await w.run(12 * SECONDS);
    assert.equal(paceOf(bo, 'Ana'), null, 'paused run');
    assert.equal(linkTo(bo, 'Ana').getRate(), 100);
    ana.choose('GO ON');
    await w.run(15 * SECONDS);
    assert.equal(paceOf(bo, 'Ana'), 370);
    ana.key();
    ana.choose('SAVE RUN');
    await w.run(12 * SECONDS);
    assert.equal(paceOf(bo, 'Ana'), null, 'the run is over');
    ana.model.startRun();
    await w.run(15 * SECONDS);
    assert.equal(paceOf(bo, 'Ana'), 370);
    return [ana, bo];
}

test('by radio: friends see my pace during a run, and only then', async () => {
    const w = world(21);
    const [ana, bo] = await together(w, '');
    let missing = 0;
    w.loss = 0.2;
    for (let i = 0; i < 60; i++) {
        await w.run(SECONDS);
        if (paceOf(bo, 'Ana') !== 370) missing++;
    }
    assert.ok(missing <= 2, `${missing} s without pace`);
    w.near = false;
    await w.run(10 * SECONDS);
    assert.equal(paceOf(bo, 'Ana'), 370);
    await w.run(6 * SECONDS);
    assert.equal(paceOf(bo, 'Ana'), null, 'stale');
    ana.stop();
});

test('over the server: the same', async (t) => {
    const w = online(t, 22);
    w.near = false;
    const [, bo] = await together(w, URL);
    w.online = false;
    await w.run(18 * SECONDS);
    assert.equal(paceOf(bo, 'Ana'), null, 'stale');
});

test('nobody in between can tell a run: same times, sizes and rooms, same radio pattern', async (t) => {
    const seen = [];
    for (const isRun of [false, true]) {
        const w = online(t, 23);
        const [ana] = circle(w, { Ana: 150, Bo: 140 }, [['Ana', 'Bo']], { url: URL });
        w.near = false;
        ana.speed = 3;
        if (isRun) ana.model.startRun();
        await w.run(60 * SECONDS);
        seen.push(JSON.stringify([requestsOf(w, ana).map((r) => [r.at, r.mail.map((m) => [m.slice(0, 32), m.length])]), w.air.filter((p) => p.from === ana).map((p) => [p.packet.length, p.packet[0], p.packet[1]])]));
    }
    assert.ok(seen[0].length > 1000);
    assert.equal(seen[0], seen[1]);
});

test('distance, time and place are not sent', async () => {
    const sent = [];
    for (const meters of [100, 7000]) {
        const w = world(4);
        const [ana] = circle(w, { Ana: 150, Bo: 140 }, [['Ana', 'Bo']]);
        ana.speed = 3;
        ana.model.startRun();
        Object.assign(ana.recording, { distance: $.flt(meters), time: meters * 400 });
        await w.run(12 * SECONDS);
        sent.push(JSON.stringify(w.air.map((p) => p.packet)));
    }
    assert.equal(sent[0], sent[1]);
});

test('put aside by the watch and back again: the run is saved, the app is alive', async () => {
    const [w, a] = await running({}, [['Sam', 128]]);
    a.recording.time = 90000;
    a.app.onStop(null);
    assert.equal(a.saved, true);
    assert.equal(a.timer, null);
    await w.run(60 * SECONDS);
    a.app.onStart(null);
    a.hr = 99;
    await w.run(3 * SECONDS);
    assert.equal(a.model.sensor.getRate(), 99);
    assert.ok(w.channels.some((c) => c.watch === a), 'radio is on again');
    a.stop();
});
