// The start button, double presses, and what a tap means after a run
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world, circle, messageOf, linkTo, rateOf } = require('./helpers');

const SECONDS = 1000;
const title = (a) => a.top().view._title;

async function alone() {
    const w = world(51);
    const a = new Watch(w).start();
    await w.run(3 * SECONDS);
    return [w, a];
}

async function friends(seed, count) {
    const w = world(seed);
    const rates = { Ana: 70, Bo: 80, Cy: 90 };
    const names = Object.keys(rates).slice(0, count + 1);
    const watches = circle(w, Object.fromEntries(names.map((n) => [n, rates[n]])), names.slice(1).map((n) => ['Ana', n]));
    await w.until(() => names.slice(1).every((n) => rateOf(watches[0], n)) && watches.slice(1).every((x) => rateOf(x)), 60 * SECONDS);
    return [w, ...watches];
}

test('the start button opens the menu, and only START RUN starts a run', async () => {
    const [w, a] = await alone();
    a.press();
    assert.equal(title(a), 'MENU');
    assert.ok(!a.model.run.isActive());
    a.back();
    await w.run(SECONDS);
    a.press();
    await w.run(SECONDS);
    a.press(); // the first row
    assert.equal(a.views.length, 1);
    assert.ok(a.recording.on);
    await w.run(SECONDS);
    a.press();
    assert.equal(title(a), 'PAUSED');
    assert.equal(a.recording.on, false);
    await w.run(SECONDS);
    a.press();
    assert.equal(a.views.length, 1);
    assert.ok(a.recording.on);
});

test('a double press opens one menu and chooses nothing in it', async () => {
    const [w, a] = await alone();
    const { delegate } = a.top();
    a.press();
    delegate.onKey({ getKey: () => 4 }); // still on its way to the heart screen
    delegate.onActionMenu();
    assert.equal(a.views.length, 2);
    a.press();
    await w.run(600);
    a.press();
    assert.equal(a.views.length, 2);
    assert.ok(!a.model.run.isActive());
    await w.run(200);
    a.press();
    assert.ok(a.model.run.isActive());
});

test('a double press on START RUN does not pause, on pause it does not go on', async () => {
    const [w, a] = await alone();
    a.press();
    await w.run(SECONDS);
    const menu = a.top();
    a.press();
    const session = a.recording;
    menu.delegate.onSelect(menu.view.items[0]);
    a.press();
    assert.equal(a.views.length, 1);
    assert.equal(a.recording, session, 'one run');
    assert.ok(session.on);
    await w.run(SECONDS);
    const { delegate } = a.top();
    a.press();
    delegate.onKey({ getKey: () => 4 });
    a.press();
    assert.equal(a.views.length, 2);
    assert.equal(session.on, false);
});

test('a double press on save or delete does only that', async () => {
    for (const label of ['SAVE RUN', 'DELETE RUN']) {
        const [w, a] = await alone();
        a.startRun();
        await w.run(SECONDS);
        a.press();
        await w.run(SECONDS);
        const twice = (name) => {
            const { view, delegate } = a.top();
            const item = view.items.find((i) => i.label === name);
            delegate.onSelect(item);
            return () => delegate.onSelect(item);
        };
        let again = twice(label);
        if (label === 'DELETE RUN') {
            a.press();
            assert.equal(title(a), 'DELETE?');
            await w.run(SECONDS);
            again = twice(label);
        }
        again();
        a.press();
        assert.equal(a.views.length, 1);
        assert.ok(!a.model.run.isActive());
        assert.equal(a.saved, label === 'SAVE RUN');
    }
});

test('with a message: the button replies on its own screen, and pauses in a run', async () => {
    const [w, a, b] = await friends(52, 1);
    b.tapHeart();
    assert.ok(await w.until(() => messageOf(a) === 'Bo', 10 * SECONDS));
    a.press();
    assert.equal(a.model.replyText, null, 'too early');
    await w.run(SECONDS);
    a.press();
    assert.ok(a.model.replyText);
    await w.run(20 * SECONDS);
    a.startRun();
    await w.run(SECONDS);
    b.tapHeart();
    assert.ok(await w.until(() => messageOf(a) === 'Bo', 10 * SECONDS));
    a.press();
    assert.equal(title(a), 'PAUSED');
    assert.equal(a.model.replyText, null);
});

test('a tap after the run goes to the friend on the screen, not to the last message', async () => {
    const [w, a, b, c] = await friends(53, 2);
    const viewed = a.model.link.viewed.friend.name;
    const other = viewed === 'Bo' ? c : b;
    a.startRun();
    await w.run(SECONDS);
    other.tapHeart();
    assert.ok(await w.until(() => messageOf(a) !== null, 10 * SECONDS));
    await w.run(SECONDS);
    a.press();
    await w.run(SECONDS);
    a.choose('SAVE RUN');
    a.tapHeart();
    assert.ok(linkTo(a, viewed).isTapWaiting());
    assert.ok(!linkTo(a, viewed === 'Bo' ? 'Cy' : 'Bo').isTapWaiting());
});

test('a tap that cannot be sent says why, also while another notice shows', async () => {
    const [w, a, b] = await friends(54, 1);
    b.close();
    await w.run(40 * SECONDS);
    a.model.showNotice('RUN SAVED');
    a.tapHeart();
    assert.ok(['FRIEND IS AWAY', 'FRIEND LOST'].includes(a.status()), a.status());
});
