// Sharing while the app is closed: the switch, the pulse and its age
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world, linkTo, rateOf } = require('./helpers');
const { SECONDS, MINUTES, switchOn, switchOff, age, from, two } = require('./closed-helpers');

test('off, as it is at first: closed means not a single request and no background event', async (t) => {
    const [w, a, b] = await two(t, 1, { ana: false, bo: false });
    assert.ok(linkTo(b).closed.counter > 0);
    assert.equal(linkTo(b).closed.rate, 0, 'the server does not even keep my pulse');
    a.swipeLeft();
    assert.equal(a.top().view.items.find((i) => i.label === 'SHARING').value, 'ONLY WHEN OPEN');
    a.back();
    a.close();
    const [live, later] = [a.requests, from(w, a).length];
    await w.run(30 * MINUTES);
    assert.deepEqual([a.requests, from(w, a).length, a.background, a.backgroundRuns], [live, later, null, undefined]);
    assert.equal(age(b), null);
    // The sender is told as before
    b.tapHeart();
    assert.ok(await w.until(() => b.status() === 'FRIEND IS AWAY' || b.status() === 'NOT DELIVERED', 40 * SECONDS));
    assert.equal(linkTo(b).closed.tapId, 0);
});

test('the switch explains first, going back changes nothing, off stops everything', async (t) => {
    const [w, a, b] = await two(t, 2, { ana: false });
    a.swipeLeft();
    a.choose('SHARING');
    assert.ok(a.texts().join(' ').includes('every 5 minutes'));
    a.back();
    assert.equal(a.G.Closed.isOn(), false);
    a.back();
    switchOn(a);
    assert.ok(!a.background, 'nothing in the background while open');
    a.close();
    assert.equal(a.background, 300);
    await w.run(6 * MINUTES);
    assert.equal(a.backgroundRuns, 1);
    a.open();
    assert.equal(a.background, null);
    switchOff(a);
    await w.run(MINUTES);
    a.close();
    assert.equal(a.background, null);
    const count = from(w, a).length;
    await w.run(30 * MINUTES);
    assert.equal(from(w, a).length, count);
    assert.equal(linkTo(b).isClosedOn(), false);
});

test('without a server it cannot be switched on', async () => {
    const a = new Watch(world(3)).start();
    switchOn(a);
    assert.equal(a.G.Closed.isOn(), false);
    a.close();
    assert.ok(!a.background);
});

test('closed: value with its age, dim, without a beat, then "--"', async (t) => {
    const [w, a, b] = await two(t, 4);
    b.model.setFeel(1);
    a.close();
    a.hr = 64;
    await w.run(25 * SECONDS);
    assert.equal(rateOf(b), null, 'the 15 second rule stays');
    assert.equal(b.status(), 'Ana 1 MIN AGO');
    assert.equal(b.model.getClosedRate(), 71);
    const vibes = b.vibes.length;
    let oldest = 0;
    for (let i = 0; i < 40; i++) {
        await w.run(30 * SECONDS);
        assert.equal(rateOf(b), null);
        assert.equal(b.model.friendBeat.frame, 0);
        oldest = Math.max(oldest, age(b));
        assert.ok(age(b) !== null && b.status().endsWith('MIN AGO'));
    }
    assert.equal(b.model.getClosedRate(), 64);
    assert.ok(oldest >= 5 && oldest <= 8, `${oldest}`);
    assert.equal(b.vibes.length, vibes);
    const body = b.G.Palette.FRIENDS[linkTo(b).friend.color];
    const colors = new Set(b.draw().map((d) => d[5]));
    assert.ok(colors.has(body[2]) && !colors.has(body[1]) && !colors.has(0xffffff));
    b.swipeLeft();
    b.choose('FRIENDS');
    assert.ok(!b.draw().some((d) => d[5] === 0xffffff && d[1] > 250), 'dim in the list too');
    b.back();
    // The phone of Ana is gone
    a.phone = false;
    await w.run(9 * MINUTES);
    assert.ok(age(b) > 8);
    await w.run(9 * MINUTES);
    assert.equal(age(b), null);
    assert.equal(b.status(), 'FRIEND IS AWAY');
    // Open again: live at once
    a.phone = true;
    a.open();
    assert.ok(await w.until(() => rateOf(b) === 64, 20 * SECONDS));
    assert.equal(b.status(), 'TAP TO SEND');
});

test('the time is that of the measurement, and nothing is made up', async (t) => {
    const [w, a, b] = await two(t, 5);
    a.close();
    a.hr = null;
    const at = a.seconds();
    a.history = [{ heartRate: null, when: { value: () => at } }, { heartRate: 255, when: { value: () => at } }, { heartRate: 58, when: { value: () => at - 120 } }];
    await w.run(5.5 * MINUTES);
    assert.equal(b.model.getClosedRate(), 58);
    assert.ok(age(b) >= 7 && age(b) <= 8, `${age(b)}`);
    a.history = [{ heartRate: 61, when: { value: () => at - 5000 } }];
    await w.run(5 * MINUTES);
    assert.equal(b.model.getClosedRate(), null, 'too old to be sent');
});
