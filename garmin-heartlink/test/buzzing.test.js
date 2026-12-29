// HEARTBEAT and BUZZING in the menu: what vibrates, and what does not
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world, circle, befriend, rateOf, countPlays, messageOf, overlaps } = require('./helpers');
const { $ } = require('./watch');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

const row = (a, label) => a.top().view.items.find((i) => i.label === label);
//! Vibrations since then that can be felt, as alert, message, hint, breathe or beat
function kinds(a, from) {
    const name = (v) => {
        if (v.ms === 2200) return 'alert';
        if (v.steps.length === 7) return 'message';
        if (v.steps.length === 1) return v.steps[0][1] === 300 ? 'hint' : 'breathe';
        return v.steps[0][0] === 25 ? 'breathe' : 'beat';
    };
    return a.vibes.filter((v) => v.at >= from && v.steps.some(([strength]) => strength > 0)).map(name);
}
const count = (list, kind) => list.filter((k) => k === kind).length;

function start(options, friends = []) {
    const w = world(41);
    const a = new Watch(w, options).start();
    befriend(a, friends);
    return [w, a];
}
function toggle(a) {
    while (a.views.length > 1) a.pop();
    a.swipeLeft();
    a.choose('BUZZING');
    const { value } = row(a, 'BUZZING');
    a.back();
    return value;
}
function receive(a, index = 0) {
    const [link] = a.model.link.friends.slice(index);
    link.pulse = $.create(a.G.Pulse, [link, 92, []]);
}

test('menu rows: HEARTBEAT with the choice, BUZZING below it toggles in place', async () => {
    const [w, a] = start({}, [['Sam', 90]]);
    a.swipeLeft();
    const { items } = a.top().view;
    assert.deepEqual(items.slice(2, 5).map((i) => [i.label, i.value]), [['HEARTBEAT', 'MY PULSE'], ['BUZZING', 'ON'], ['FRIENDS', '']]);
    const open = a.top().view;
    a.choose('BUZZING');
    assert.equal(a.top().view, open);
    assert.equal(row(a, 'BUZZING').value, 'OFF');
    a.choose('BUZZING');
    assert.equal(row(a, 'BUZZING').value, 'ON');
    for (const choice of ['FRIEND', 'OFF', 'MY PULSE']) {
        a.choose('HEARTBEAT');
        assert.deepEqual(a.top().view.items.map((i) => i.label), ['MY PULSE', 'FRIEND', 'OFF']);
        a.choose(choice);
        a.swipeLeft();
        assert.equal(row(a, 'HEARTBEAT').value, choice);
    }
    a.back();
    a.model.startRun();
    await w.run(SECONDS);
    a.swipeLeft();
    assert.deepEqual(a.top().view.items.slice(0, 2).map((i) => [i.label, i.value]), [['HEARTBEAT', 'OFF'], ['BUZZING', 'ON']]);
    a.choose('BUZZING');
    assert.equal(row(a, 'BUZZING').value, 'OFF');
});

test('both choices are there after a restart. A run starts without heartbeat and does not change the choice.', async () => {
    const [w, a] = start({}, [['Sam', 90]]);
    const choices = () => [a.model.getFeelChoice(), a.G.Buzz.isOn];
    const restart = () => { a.close(); a.open(); return choices(); };
    assert.deepEqual(choices(), [0, true]);
    a.model.setFeel(1);
    toggle(a);
    assert.deepEqual(restart(), [1, false]);
    a.model.setFeel(2);
    toggle(a);
    assert.deepEqual(restart(), [2, true]);
    a.model.setFeel(0);
    a.model.startRun();
    assert.equal(a.model.getFeelChoice(), 2);
    await w.run(SECONDS); // the hint of the last toggle
    const from = w.time;
    await w.run(10 * SECONDS);
    assert.deepEqual(kinds(a, from), []);
    a.model.setFeel(1);
    assert.equal(a.model.getFeelChoice(), 1);
    a.model.finishRun(false);
    assert.equal(a.model.getFeelChoice(), 0);
    assert.deepEqual(restart(), [0, true]);
    a.model.startRun();
    assert.equal(a.model.getFeelChoice(), 2, 'off again');
    for (const junk of ['"x"', '7', '-1', '[]', 'null']) {
        a.storage.set('heartbeat', junk);
        a.storage.set('buzzing', junk);
        assert.deepEqual(restart(), [0, true], junk);
    }
});

for (const isOn of [true, false]) {
    test(`buzzing ${isOn ? 'on' : 'off'}: heartbeat, hints and breathing${isOn ? '' : ' are silent'}, warnings buzz`, async () => {
        const [w, a] = start({}, [['Sam', 90]]);
        if (!isOn) toggle(a);
        const during = async (ms) => { const from = w.time; await w.run(ms); return kinds(a, from); };
        const expect = (list, kind, least) => (isOn ? assert.ok(count(list, kind) >= least, `${kind} in ${list}`) : assert.deepEqual(list, []));
        await w.run(SECONDS);
        for (const feel of [0, 1]) {
            a.model.setFeel(feel);
            const engine = feel ? a.model.friendBeat : a.model.myBeat;
            let frames = 0;
            const tick = engine.tick;
            engine.tick = function (...args) { const isStart = tick.apply(this, args); frames += isStart ? 1 : 0; return isStart; };
            befriend(a, [['Sam', 90]]);
            expect(await during(10 * SECONDS), 'beat', 8);
            assert.ok(frames >= 8, 'the heart still beats on the screen');
        }
        a.model.setFeel(2);
        a.moveBar = 2;
        expect(await during(5 * SECONDS), 'hint', 1);
        assert.equal(a.status(), 'TIME TO MOVE');
        a.swipeLeft();
        a.choose('BREATHE');
        expect(await during(21 * SECONDS), 'breathe', 4);
        a.back();
        a.back();
        // At rest, still high, and in a run
        a.profile.sleepTime = null;
        a.model._movedAt -= 10 * MINUTES;
        a.hr = 140;
        const from = w.time;
        assert.ok(await w.until(() => a.top().view.kind === 4, MINUTES));
        a.back();
        assert.ok(await w.until(() => a.top().view.kind === 5, 6 * MINUTES));
        a.back();
        a.model.startRun();
        a.hr = 190;
        assert.ok(await w.until(() => a.top().view.kind === 1, 2 * MINUTES));
        const all = kinds(a, from);
        assert.equal(count(all, 'alert'), 3, `${all}`);
        a.hr = 120;
        const calm = w.time;
        assert.ok(await w.until(() => a.status() === 'GOOD PACE!', MINUTES));
        expect(kinds(a, calm + 1), 'hint', 1); // without the warning of that moment
        assert.deepEqual(overlaps(a), []);
    });
}

test("off: a friend's pulse is received, shown and acknowledged, the friend sees no difference", async () => {
    const seen = [];
    for (const isOn of [true, false]) {
        const w = world(42);
        const [a, b] = circle(w, { Ana: 71, Bo: 92 }, [['Ana', 'Bo']]);
        assert.ok(await w.until(() => rateOf(b, 'Ana') === 71 && rateOf(a, 'Bo') === 92, MINUTES));
        a.model.setFeel(2);
        if (!isOn) toggle(a);
        const plays = countPlays(a);
        const from = w.time;
        b.tapHeart();
        const said = [];
        for (let i = 0; i < 80; i++) {
            await w.run(250);
            if (said[said.length - 1] !== b.status()) said.push(b.status());
            if (messageOf(a) === 'Bo' && a.model.pulseBeat.frame) said.beating = true;
        }
        assert.deepEqual(plays, [92]);
        assert.ok(said.beating, 'message box and beating heart');
        assert.ok(said.includes('Ana GOT IT'), `${said}`);
        const felt = kinds(a, from);
        assert.deepEqual([count(felt, 'message'), count(felt, 'beat') > 10, felt.length > 0], isOn ? [1, true, true] : [0, false, false]);
        seen.push([...said].join());
    }
    assert.equal(seen[0], seen[1]);
});

test('switched while a pulse is played: silent at once, one hint and the rest of the heartbeat after that', async () => {
    const [w, a] = start({}, [['Sam', 90]]);
    a.model.setFeel(2);
    await w.run(SECONDS);
    receive(a);
    await w.run(3 * SECONDS);
    a.back(); // the heartbeat goes on
    assert.ok(a.model.playing);
    const off = w.time;
    assert.equal(toggle(a), 'OFF');
    const last = a.vibes[a.vibes.length - 1];
    assert.deepEqual([last.at, last.steps], [off, [[0, 50]]], 'silence in place of a rest');
    await w.run(3 * SECONDS);
    assert.ok(a.model.playing);
    assert.deepEqual(kinds(a, off), []);
    const on = w.time;
    assert.equal(toggle(a), 'ON');
    await w.run(3 * SECONDS);
    const [first, ...rest] = kinds(a, on);
    assert.equal(first, 'hint');
    assert.ok(rest.length >= 3 && rest.every((k) => k === 'beat'), `${rest}`);
    const felt = a.vibes.filter((v) => v.at >= on);
    assert.ok(felt[1].at >= felt[0].at + felt[0].ms);
});

test('a warning that is sounding is not cut', async () => {
    const [w, a] = start();
    a.model.setFeel(2);
    a.model.startRun();
    a.hr = 190;
    assert.ok(await w.until(() => a.top().view.kind === 1, 2 * MINUTES));
    a.back();
    const { length } = a.vibes;
    toggle(a);
    toggle(a);
    assert.equal(a.vibes.length, length);
    await w.run(3 * SECONDS);
    a.hr = 120;
    toggle(a);
    toggle(a);
    assert.equal(a.vibes.length, length + 2);
});

test('the sign: only with buzzing off, not in a run', async () => {
    const [w, a] = start();
    const signs = () => {
        const { icon } = a.G.Pixel;
        let found = 0;
        a.G.Pixel.icon = function (...args) { found += args[4] === a.G.Pixel.ICON_MUTED ? 1 : 0; return icon.apply(a.G.Pixel, args); };
        a.draw();
        a.G.Pixel.icon = icon;
        return found;
    };
    await w.run(SECONDS);
    assert.equal(signs(), 0);
    toggle(a);
    assert.equal(signs(), 1);
    a.swipeUp();
    assert.equal(signs(), 1);
    a.model.startRun();
    assert.equal(signs(), 0);
    a.model.finishRun(false);
    toggle(a);
    assert.equal(signs(), 0);
});

test('a new run starts without heartbeat, whatever the last run had', async () => {
    const [w, a] = start();
    a.startRun();
    a.model.setFeel(0);
    a.model.finishRun(false);
    a.startRun();
    assert.equal(a.model.getFeelChoice(), 2);
    await w.run(SECONDS);
});

test('switched on: the confirmation does not mix with a heartbeat', async () => {
    const [w, a] = start();
    a.hr = 110;
    await w.run(3 * SECONDS);
    for (let i = 0; i < 20; i++) {
        toggle(a);
        await w.run(1050);
        toggle(a);
        await w.run(1050);
    }
    const felt = a.vibes.filter((v) => v.steps.some(([strength]) => strength > 0));
    const hints = felt.filter((v) => v.steps.length === 1);
    assert.equal(hints.length, 20);
    for (const hint of hints) {
        assert.ok(!felt.some((v) => v.at > hint.at && v.at < hint.at + 600));
    }
});
