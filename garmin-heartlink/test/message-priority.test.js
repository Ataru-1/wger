// The message in a run and next to alerts, and the screen with both hearts
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world, circle, view, friendRate, rateOf, linkTo, countPlays, messageOf, overlaps, openPairing, type } = require('./helpers');
const { $ } = require('./watch');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;
const isAttention = (v) => v.steps.length === 7;
const isAlert = (v) => v.ms === 2200;

//! Ana views Cy, and Bo is a friend too
async function three(seed) {
    const w = world(seed);
    const watches = circle(w, { Ana: 71, Bo: 92, Cy: 111 }, [['Ana', 'Cy'], ['Ana', 'Bo']]);
    const [a, b, c] = watches;
    assert.ok(await w.until(() => friendRate(a) === 111 && rateOf(a, 'Bo') === 92 && friendRate(b) === 71 && friendRate(c) === 71, 2 * MINUTES));
    return [w, ...watches];
}
const isMessage = (watch) => watch.top().view instanceof watch.G.MessageView;

test('in a run: short, on the run screen, and a tap answers the sender', async () => {
    const [w, a, b, c] = await three(6);
    const plays = [countPlays(b), countPlays(c)];
    a.startRun();
    b.tapHeart();
    assert.ok(await w.until(() => messageOf(a) === 'Bo', 10 * SECONDS));
    assert.equal(a.views.length, 1);
    await w.run(SECONDS);
    a.tap(20, 200);
    await w.run(20 * SECONDS);
    assert.equal(messageOf(a), null);
    assert.deepEqual(plays, [[71], []]);
    const from = w.time;
    b.tapHeart();
    await w.until(() => messageOf(a), 10 * SECONDS);
    await w.until(() => !messageOf(a), 20 * SECONDS);
    assert.ok(w.time - from < 10 * SECONDS);
    assert.equal(a.model.playing, null);
    a.tap(20, 200);
    await w.run(10 * SECONDS);
    assert.deepEqual(plays, [[71], [71]], 'and to the viewed friend afterwards');
});

test('a high pulse alert goes first, the message waits', async () => {
    const [w, a, b] = await three(7);
    a.startRun();
    a.model.setFeel(0);
    a.hr = 185;
    const { AlertView } = a.G;
    const alerts = () => a.vibes.filter(isAlert).length;
    // Bo's message is open when the alert comes
    await w.until(() => a.model._guard._above >= 21, 40 * SECONDS);
    b.tapHeart();
    assert.ok(await w.until(() => alerts() === 1, 40 * SECONDS));
    await w.run(500);
    assert.ok(AlertView.isOpen());
    assert.equal(messageOf(a), null);
    const plays = countPlays(a);
    b.tapHeart();
    await w.run(8 * SECONDS);
    assert.deepEqual(plays, [92]);
    assert.ok(AlertView.isOpen() && messageOf(a) === null);
    assert.ok(await w.until(() => messageOf(a) === 'Bo', 15 * SECONDS), 'after the alert has closed');
    const alert = a.vibes.find(isAlert);
    assert.ok(a.vibes.every((v) => v === alert || v.at >= alert.at + alert.ms || v.at <= alert.at));
});

test('an alert takes the place of an open message', async () => {
    const [w, a, b] = await three(8);
    a.swipeLeft();
    b.tapHeart();
    await w.until(() => isMessage(a), 10 * SECONDS);
    a.model.alert = 4;
    await w.run(1100);
    assert.equal(a.top().view.kind, 4);
    assert.equal(a.views.length, 3);
    await w.run(20 * SECONDS);
    assert.equal(a.top().view.kind, 4, 'the message does not close it');
    a.back();
    await w.run(SECONDS);
    assert.ok(isMessage(a), 'the pulse had hardly begun, so it comes again');
    a.back();
    assert.equal(a.views.length, 2, 'the menu is still there');
});

test('both hearts: swipe up or down, each with its own beat, remembered', async () => {
    const [w, a, b, c] = await three(9);
    assert.equal(a.model.getPage(), 0, 'one heart at first');
    a.swipeUp();
    assert.equal(a.model.getPage(), 1);
    a.swipeDown();
    assert.equal(a.model.getPage(), 0);
    a.swipeDown();
    assert.equal(a.model.getPage(), 1);
    const starts = { myBeat: 0, friendBeat: 0 };
    const last = {};
    for (let i = 0; i < 600; i++) {
        await w.run(50);
        for (const x of Object.keys(starts)) {
            const { frame } = a.model[x];
            if (frame === 2 && last[x] !== 2) starts[x]++;
            last[x] = frame;
        }
    }
    assert.ok(Math.abs(starts.myBeat - 35.5) <= 2 && Math.abs(starts.friendBeat - 55.5) <= 2, JSON.stringify(starts));
    const plays = [countPlays(b), countPlays(c)];
    a.tap(20, 330);
    assert.equal(a.status(), 'TAP TO SEND', 'beside the hearts nothing happens');
    a.tap(90, 160); // on mine
    await w.run(20 * SECONDS);
    a.tap(300, 160); // on the other
    await w.run(20 * SECONDS);
    assert.deepEqual(plays, [[], [71, 71]]);
    for (const [feel, rate] of [[0, 71], [1, 111], [2, 0]]) {
        a.model.setFeel(feel);
        const from = a.vibes.length;
        await w.run(30 * SECONDS);
        assert.ok(Math.abs(a.vibes.length - from - rate / 2) <= 2, `feel ${feel}`);
    }
    assert.deepEqual(overlaps(a), []);
    a.stop();
    const again = new Watch(w, { storage: a.storage, properties: a.properties }).start();
    assert.equal(again.model.getPage(), 1);
    again.startRun();
    again.swipeUp();
    assert.equal(again.model.getPage(), 1, 'not in a run');
});
