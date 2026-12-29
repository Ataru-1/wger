// The message about a friend's pulse, the reply, and the screen with both hearts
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

test('buzz, message, heartbeat. A tap answers the sender, not the friend I view.', async () => {
    const [w, a, b, c] = await three(1);
    const plays = [countPlays(b), countPlays(c)];
    b.tapHeart();
    assert.ok(await w.until(() => messageOf(a) === 'Bo', 10 * SECONDS));
    assert.ok(isMessage(a));
    const from = w.time;
    await w.run(200);
    a.tap(195, 195);
    assert.equal(a.model.replyText, null, 'a finger that was already on its way');
    await w.run(2 * SECONDS);
    const [first, ...beats] = a.vibes.filter((v) => v.at >= from - 100);
    assert.ok(isAttention(first));
    assert.ok(beats.length > 1 && beats.every((v) => !isAttention(v) && v.at >= first.at + first.ms));
    const id = linkTo(a, 'Bo')._tapId;
    a.tap(195, 195);
    assert.equal(a.model.replyText, 'SENDING TO Bo');
    assert.ok(await w.until(() => a.model.replyText === 'Bo FELT IT', 2400));
    await w.run(500);
    a.tap(195, 195);
    assert.equal(linkTo(a, 'Bo')._tapId, id + 1, 'one reply');
    assert.ok(await w.until(() => a.views.length === 1, 4 * SECONDS));
    await w.run(20 * SECONDS);
    assert.deepEqual(plays, [[71], []], 'once, and only to Bo');
    assert.equal(linkTo(a).friend.name, 'Cy');
    a.tapHeart();
    await w.run(20 * SECONDS);
    assert.deepEqual(plays, [[71], [71]], 'later taps go to Cy again');
    for (const x of [a, b, c]) assert.deepEqual(overlaps(x), []);
});

test('the heartbeat lasts 12 seconds, also when the message is closed at once', async () => {
    const [w, a, b] = await three(2);
    a.model.setFeel(2);
    b.tapHeart();
    await w.until(() => messageOf(a), 10 * SECONDS);
    const from = w.time;
    a.back();
    assert.equal(a.views.length, 1);
    await w.run(30 * SECONDS);
    const felt = a.vibes.filter((v) => v.at >= from && !isAttention(v));
    const last = felt[felt.length - 1].at - from;
    assert.ok(last > 11 * SECONDS && last <= 12.1 * SECONDS, `${last}`);
    assert.ok(Math.abs(felt.length - 12 * 92 / 60) <= 2, 'at the rate of the friend');
});

test('tapping without end does not pile up', async () => {
    const [w, a, b, c] = await three(3);
    for (let i = 0; i < 20; i++) { b.tapHeart(); c.tapHeart(); await w.run(1500); assert.ok(a.model._waiting.length <= 2); }
    await w.run(26 * SECONDS);
    assert.equal(a.model.playing, null);
    assert.equal(a.views.length, 1);
    assert.deepEqual(overlaps(a), []);
});

test('over menus and other screens, and back to the same place', async () => {
    const [w, a, b] = await three(4);
    const interrupted = async () => {
        const { view, delegate } = a.top();
        b.tapHeart();
        assert.ok(await w.until(() => isMessage(a), 10 * SECONDS));
        await w.run(14 * SECONDS);
        assert.equal(a.top().view, view);
        assert.equal(a.top().delegate, delegate);
    };
    a.swipeLeft();
    await interrupted();
    a.choose('ALERTS');
    a.choose('RUN LIMIT');
    await interrupted();
    a.back();
    a.back();
    a.back();
    a.swipeLeft();
    a.choose('MY STATS');
    a.choose('MY HEART');
    a.tap(195, 195);
    await interrupted();
    assert.equal(a.top().view._page, 1);
    a.back();
    a.back();
    a.choose('BREATHE');
    const from = w.time;
    await interrupted();
    assert.ok(a.model.isBreathing);
    assert.deepEqual(overlaps(a).filter((v) => v.at > from), []);
    a.back();
    a.back();
    assert.equal(a.views.length, 1);
});

test('while typing: the digits stay, and the keyboard for the name is not covered', async () => {
    const w = world(5);
    const [a] = circle(w, { Ana: 71, Bo: 92 }, [['Ana', 'Bo']]);
    const c = new Watch(w).start();
    const enters = openPairing(a, 'ENTER CODE');
    openPairing(c, 'SHOW CODE');
    assert.ok(await w.until(() => enters.state === 1, 2 * MINUTES));
    type(a, '123');
    const send = () => { linkTo(a).pulse = $.create(a.G.Pulse, [linkTo(a), 92, []]); };
    send();
    await w.run(SECONDS);
    assert.ok(isMessage(a));
    a.back();
    assert.equal(a.top().view._typed, '123');
    a.back();
    await w.run(15 * SECONDS);

    a.swipeLeft();
    a.choose('MY NAME');
    send();
    await w.run(20 * SECONDS);
    assert.ok(!isMessage(a));
    a.top().delegate.onTextEntered('Anna', true);
    a.pop();
    await w.run(SECONDS);
    assert.ok(isMessage(a), 'it comes afterwards');
    a.back();
    await w.run(15 * SECONDS);
    a.choose('MY NAME');
    a.top().delegate.onCancel();
    a.pop();
    send();
    await w.run(SECONDS);
    assert.ok(isMessage(a));
});
