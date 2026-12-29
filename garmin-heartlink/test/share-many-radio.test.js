// Eight friends near by, with the four radio channels the app asks for
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { DIRECT, world, circle, route, rateOf, friendRate, countPlays, messageOf, gaps } = require('./helpers');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

test('eight friends near by: the viewed one without gap, a tap from each arrives', async () => {
    const w = world(8);
    const names = Array.from({ length: 8 }, (_, i) => `F${i}`);
    const [a, ...others] = circle(w, Object.fromEntries([['Ana', 71], ...names.map((n, i) => [n, 80 + i])]), names.map((n) => ['Ana', n]));
    a.maxChannels = 4;
    assert.ok(await w.until(() => names.every((n) => rateOf(a, n) !== null) && others.every((x) => friendRate(x) === 71), 3 * MINUTES));
    assert.equal(route(a), DIRECT);
    const channel = () => w.channels.find((c) => c.watch === a && !c.transmits && c.config.deviceNumber === 1001);
    const before = channel();
    const [viewed, ...rest] = await gaps(w, 120, names.map((n) => [a, n]));
    assert.equal(viewed, 0);
    assert.ok(before && channel() === before, 'the viewed friend keeps the channel');
    assert.ok(Math.max(...rest) <= 50, `the others may show "--" for moments: ${rest}`);
    const plays = countPlays(a);
    others.forEach((x) => x.tapHeart());
    await w.run(35 * SECONDS);
    assert.deepEqual(plays.sort(), names.map((_, i) => 80 + i));
    assert.ok(a.model._waiting.length <= 8);
    await w.run(MINUTES);
    assert.equal(messageOf(a), null);
    assert.equal(a.model.playing, null);
});
