// Results of runs and the dashboards behind MY STATS
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world, befriend, circle, linkTo, removeFriend, online, URL } = require('./helpers');
const { $ } = require('./watch');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

//! All texts on the screen with their place
function written(a) {
    const { Pixel } = a.G;
    const { writeAt, widthOf } = Pixel;
    const out = [];
    Pixel.writeAt = function (dc, left, top, cell, text, color) {
        if (text.length) out.push({ text, left, top, right: left + widthOf.call(Pixel, text, cell), bottom: top + 7 * cell });
        return writeAt.call(Pixel, dc, left, top, cell, text, color);
    };
    a.draw();
    Pixel.writeAt = writeAt;
    return out;
}
const texts = (a) => written(a).map((t) => t.text);
const says = (a, ...wanted) => { const all = texts(a); wanted.forEach((x) => assert.ok(all.includes(x), `${x} in ${all}`)); };
const stored = (a, key) => (a.storage.has(key) ? JSON.parse(a.storage.get(key)) : null);
const runs = (a) => new Proxy($.create(a.G.RunStats, []), {});

function open(a, row) {
    a.swipeLeft();
    a.choose('MY STATS');
    if (row) a.choose(row);
}
function home(a) { while (a.views.length > 1) a.pop(); }

//! The friend's run mode is on, or not
function setPace(a, index, pace) {
    const link = a.model.link.friends[index];
    link._pace = pace;
    Object.defineProperty(link, '_paceAt', { configurable: true, get: () => a.now(), set() {} });
}

function alone(options = {}, friends = []) {
    const w = world(31);
    w.drawMs = 5000;
    const a = new Watch(w, options).start();
    befriend(a, friends);
    return [w, a];
}

function save(a, meters) {
    if (meters !== undefined) a.recording.distance = $.flt(meters);
    a.key();
    a.choose('SAVE RUN');
}

//! A saved run without waiting for it
function quick(a, seconds, meters) {
    a.model.startRun();
    a.recording.time = seconds * 1000;
    save(a, meters);
    home(a);
}

test('START RUN is the first menu row, and PAUSE RUN during a run', async () => {
    const [w, a] = alone();
    a.swipeLeft();
    assert.deepEqual(a.top().view.items.map((i) => i.label), ['START RUN', 'FEEL', 'FRIENDS', 'MY STATS', 'BREATHE', 'ALERTS', 'SHARING', 'MY NAME']);
    assert.ok(!texts(a).some((t) => t === 'KM'));
    a.choose('START RUN');
    assert.equal(a.views.length, 1);
    assert.ok(a.recording.on);
    await w.run(2 * SECONDS);
    a.swipeLeft();
    assert.equal(a.top().view.items[0].label, 'PAUSE RUN');
    a.choose('PAUSE RUN');
    assert.equal(a.recording.on, false);
    a.choose('GO ON');
    assert.ok(a.recording.on && a.views.length === 1);
});

test('result: averages of real values, without the pause', async () => {
    const [w, a] = alone();
    a.hr = 140;
    a.model.startRun();
    await w.run(60 * SECONDS);
    a.hr = 160;
    await w.run(60 * SECONDS);
    a.hr = null; // the sensor has lost the pulse. The app shows the last value for 6 seconds.
    await w.run(60 * SECONDS);
    a.key();
    a.hr = 90;
    await w.run(5 * MINUTES);
    a.choose('GO ON');
    a.hr = 150;
    await w.run(60 * SECONDS);
    a.recording.time = 240 * SECONDS;
    save(a, 700);
    says(a, 'RUN SAVED', '0.70 KM', '4:00', '5:43/KM', '160', 'TAP TO CLOSE');
    const [run] = runs(a).runs;
    assert.ok(Math.abs(run.rate - 150) <= 1, `${run.rate}`);
    assert.ok(!texts(a).includes('TOGETHER WITH'));
    a.key();
    assert.equal(a.views.length, 1);
    assert.equal(a.saved, true);
});

test('nothing known: "--", no zeros', async () => {
    const [w, a] = alone();
    a.hr = null;
    a.model.startRun();
    await w.run(9 * SECONDS);
    save(a);
    const all = texts(a);
    assert.equal(all.filter((t) => t === '--').length, 3);
    assert.ok(all.includes('-- KM') && !all.some((t) => t === '0'));
    home(a);
    open(a, 'RUNS');
    says(a, '1', '0', '--');
});

test('deleted, refused and very short exits do not count, a longer exit does', async () => {
    const [w, a] = alone();
    a.model.startRun();
    await w.run(5 * SECONDS);
    a.key();
    a.choose('DELETE RUN');
    a.choose('DELETE RUN');
    assert.equal(a.views.length, 1);
    assert.equal(stored(a, 'runStats'), null);

    a.model.startRun();
    a.model.run._session.save = () => false;
    save(a, 900);
    assert.equal(a.status(), 'RUN NOT SAVED');
    assert.equal(a.views.length, 1);
    assert.equal(stored(a, 'runStats'), null);

    a.model.run.finish(false);
    a.model.startRun();
    await w.run(59 * SECONDS);
    a.close();
    assert.equal(stored(a, 'runStats'), null);
    a.open();
    a.model.startRun();
    a.hr = 133;
    await w.run(61 * SECONDS);
    a.recording.distance = $.flt(200);
    a.close();
    a.open();
    assert.equal(a.views.length, 1);
    const [run] = runs(a).runs;
    assert.deepEqual([runs(a).count, run.seconds, run.meters], [1, 61, 200]);
});

test('together: on both sides of the limits', async () => {
    const { isTogether } = new Watch(world(1)).G.RunRecord;
    for (const [seconds, run, expected] of [[59, 60, false], [60, 60, true], [60, 120, true], [60, 121, false], [149, 300, false], [150, 300, true], [299, 600, false], [299, 598, true], [300, 600, true], [300, 36000, true], [299, 36000, false]]) {
        assert.equal(isTogether(seconds, run), expected, `${seconds} of ${run}`);
    }
});

test('together: only with pulse and pace, several friends, none while paused', async () => {
    const [w, a] = alone({}, [['Sam', 128], ['Alex', 90], ['Mia', 111], ['Ben', null], ['Kim', 120]]);
    setPace(a, 0, 300);
    setPace(a, 2, 400);
    setPace(a, 3, 400); // pace, but no pulse
    a.model.startRun();
    await w.run(3 * MINUTES);
    setPace(a, 0, 600);
    a.model.link.friends[0]._hr = 138;
    a.key();
    setPace(a, 4, 330); // Kim runs only while I pause, and a little longer
    await w.run(10 * MINUTES);
    a.choose('GO ON');
    await w.run(30 * SECONDS);
    setPace(a, 4, null);
    await w.run(150 * SECONDS);
    a.recording.time = 6 * MINUTES;
    save(a, 1000);
    const { friends } = runs(a).runs[0];
    assert.deepEqual(friends.map((f) => f.id), ['f0', 'f2']);
    assert.ok(Math.abs(friends[0].rate - 133) <= 1);
    // Half of the time at 5:00, half at 10:00 is 6:40 on average, not 7:30
    assert.ok(Math.abs(friends[0].pace - 400) <= 3, `${friends[0].pace}`);
    says(a, 'TOGETHER WITH', 'SWIPE: MORE');
    a.swipeUp();
    says(a, 'Sam', 'Mia', '111', '6:40', 'TAP TO CLOSE');
    assert.ok(!texts(a).includes('Alex'));
});

test('two watches: a friend who sits does not count, one who runs does, and nothing new is sent', async (t) => {
    const w = online(t, 33);
    w.near = false;
    w.drawMs = 5000;
    const [a, b, c] = circle(w, { Ana: 110, Bo: 105, Cy: 70 }, [['Ana', 'Bo'], ['Ana', 'Cy']], { url: URL });
    await w.run(30 * SECONDS);
    a.speed = 2.7;
    b.speed = 2.7;
    c.speed = 2.7; // in a car, but no run
    a.model.startRun();
    b.model.startRun();
    await w.run(3 * MINUTES);
    save(a, 480);
    assert.deepEqual(texts(a).filter((x) => /^(Bo|Cy)$/.test(x)), ['Bo']);
    says(a, '105', '6:10');
    save(b, 480);
    says(b, 'Ana', '110');
    home(a);
    const before = w.requested.length;
    open(a, 'RUNS');
    home(a);
    await w.run(MINUTES);
    assert.equal(new Set(w.requested.slice(before).filter((r) => r.mail).flatMap((r) => r.mail.map((m) => m.length))).size, 1);
    assert.deepEqual(stored(c, 'runStats'), null);
    [a, b, c].forEach((x) => x.stop());
});

test('totals, best pace from 1 km on, and 20 runs in the list. All of it after a restart.', async () => {
    const [w, a] = alone();
    quick(a, 100, 500); // 3:20, but too short
    quick(a, 280, 999);
    assert.equal(runs(a).best, 0);
    quick(a, 300, 1000);
    quick(a, 1500, 5000);
    quick(a, 3600, 10000);
    assert.deepEqual([runs(a).best, runs(a).count, runs(a).meters, runs(a).seconds], [300, 5, 17499, 5780]);
    for (let i = 0; i < 20; i++) quick(a, 600, 2000 + i);
    a.close();
    a.day += 3;
    a.open();
    await w.run(SECONDS);
    const all = runs(a);
    assert.deepEqual([all.count, all.runs.length, all.runs[0].meters, all.runs[19].meters], [25, 20, 2000, 2019]);
    open(a, 'RUNS');
    says(a, 'RUNS', '25', 'TOGETHER', '0', '57.7 KM', '4H 56M', '4:57/KM');
    a.key();
    const { items } = a.top().view;
    assert.equal(items.length, 20);
    assert.deepEqual([items[0].label, items[0].value], ['2.02 KM', '3 DAYS AGO']);
    a.top().delegate.onSelect(items[0]);
    says(a, '3 DAYS AGO', '2.02 KM', '10:00', '4:57/KM');
    a.key();
    assert.equal(a.top().view.items.length, 20, 'back in the list');
    Object.assign(a, { distanceUnits: 1, paceUnits: 1 });
    a.pop();
    says(a, '35.8 MI', '7:58/MI');
});

test('removed friend: the run stays a run together, name, values and row are gone', async () => {
    const [w, a] = alone({}, [['Sam', 128], ['Mia', 111]]);
    setPace(a, 0, 300);
    setPace(a, 1, 300);
    a.model.startRun();
    await w.run(70 * SECONDS);
    save(a, 200);
    home(a);
    await w.run(3 * SECONDS);
    a.tapHeart();
    a.model.link.friends[1].pulse = $.create(a.G.Pulse, [a.model.link.friends[1], 111, []]);
    await w.run(9 * SECONDS);
    a.model.closeMessage();
    removeFriend(a, 'Sam');
    const { friends } = runs(a).runs[0];
    assert.deepEqual(friends.map((f) => [f.id, f.rate, f.pace]), [['', 0, 0], ['f1', 111, 300]]);
    assert.deepEqual(stored(a, 'tapStats'), [['', 1, 0, 1], ['f1', 0, 0, 1]]);
    assert.equal(runs(a).together, 1);
    const all = [...a.storage.values()].join();
    assert.ok(!all.includes('Sam') && !all.includes('"f0"'));
    open(a, 'RUNS');
    a.key();
    a.top().delegate.onSelect(a.top().view.items[0]);
    a.swipeUp();
    says(a, 'FRIEND', 'Mia', '--');
    home(a);
    // Removed in the middle of a run
    befriend(a, [['Mia', 111]]);
    a.model.link.friends[0].friend.id = 'f1';
    setPace(a, 0, 300);
    a.model.startRun();
    await w.run(70 * SECONDS);
    removeFriend(a, 'Mia');
    save(a, 200);
    assert.deepEqual(runs(a).runs[1].friends.map((f) => f.id), ['']);
});

test('another shared code is another friend', async () => {
    const w = world(3);
    const a = new Watch(w, { properties: { pairCode: 'abcdefgh-12345678' } }).start();
    const id = a.model.link.friends[0].friend.statsId();
    a.G.TapStats.add(id, 0);
    a.close();
    a.open();
    assert.equal(stored(a, 'tapStats').length, 2);
    a.close();
    a.properties.pairCode = 'zyxwvuts-87654321';
    a.open();
    assert.notEqual(a.model.link.friends[0].friend.statsId(), id);
    assert.deepEqual(stored(a, 'tapStats'), [['', 1, 0, 0]]);
});

test('heart pulses: sent, delivered, received, each once', async () => {
    const w = world(35);
    const [a, b] = circle(w, { Ana: 71, Bo: 92, Cy: 80 }, [['Ana', 'Bo'], ['Ana', 'Cy']]);
    assert.ok(await w.until(() => linkTo(a, 'Bo').getRate() === 92, MINUTES));
    a.tapHeart();
    await w.run(20 * SECONDS);
    a.tapHeart();
    await w.run(20 * SECONDS);
    b.tapHeart();
    await w.run(20 * SECONDS);
    assert.deepEqual(stored(a, 'tapStats').map((x) => x.slice(1)), [[2, 2, 1], [2, 2, 1]]);
    assert.deepEqual(stored(b, 'tapStats').map((x) => x.slice(1)), [[1, 1, 2], [1, 1, 2]]);
    // Nobody there: sent, but not delivered
    w.near = false;
    a.tapHeart();
    await w.run(50 * SECONDS);
    assert.deepEqual(stored(a, 'tapStats')[0].slice(1), [3, 2, 1]);
    // No connection at all, or no pulse: not even sent
    a.tapHeart();
    a.hr = null;
    await w.run(10 * SECONDS);
    a.tapHeart();
    assert.deepEqual(stored(a, 'tapStats')[0].slice(1), [3, 2, 1]);
    open(a, 'PULSES');
    says(a, 'SENT', '3', 'DELIVERED', '2', 'RECEIVED', '1');
    a.swipeUp();
    says(a, 'Bo', '3', '1');
    assert.ok(!texts(a).includes('Cy'));
    a.swipeUp();
    says(a, 'SENT');
    a.back();
});

test('breathing: a full minute counts, with the pulse at both ends', async () => {
    const [w, a] = alone();
    const breathe = async (ms) => { a.swipeLeft(); a.choose('BREATHE'); await w.run(ms); };
    await breathe(58 * SECONDS);
    a.key();
    a.back();
    assert.equal(stored(a, 'breathStats'), null, 'stopped early');
    a.hr = 80;
    await w.run(8 * SECONDS);
    await breathe(30 * SECONDS);
    a.hr = 70;
    await w.run(92 * SECONDS);
    a.back();
    home(a);
    assert.deepEqual(stored(a, 'breathStats'), [1, 121, 1, 80, 70]);
    await w.run(10 * SECONDS);
    assert.equal(a.model._breath, null, 'nothing goes on');
    // No pulse at the end: the session counts, without a pulse
    a.hr = 90;
    await breathe(50 * SECONDS);
    a.hr = null;
    await w.run(40 * SECONDS);
    a.close();
    assert.deepEqual(stored(a, 'breathStats').slice(2), [1, 80, 70]);
    assert.equal(stored(a, 'breathStats')[0], 2, 'also if the app is closed');
    a.open();
    open(a, 'BREATHE');
    says(a, 'SESSIONS', '2', 'MINUTES', '3', '80', '70', '-10');
    a.key();
    assert.equal(a.top().view.items.length, 6);
});

test('breathing: time under a message does not count', async () => {
    const [w, a] = alone({}, [['Sam', 128]]);
    a.swipeLeft();
    a.choose('BREATHE');
    await w.run(55 * SECONDS);
    const [sam] = a.model.link.friends;
    sam.pulse = $.create(a.G.Pulse, [sam, 128, []]);
    await w.run(3 * SECONDS);
    assert.ok(a.model.message);
    const { ms } = a.model._breath;
    a.model._messageMs = 60 * SECONDS;
    await w.run(8 * SECONDS);
    assert.ok(a.model.message);
    a.model.closeMessage();
    await w.run(SECONDS);
    assert.ok(ms > 50000 && a.model._breath.ms - ms <= SECONDS, `${a.model._breath.ms - ms}`);
    a.key();
    assert.equal(stored(a, 'breathStats'), null);
});

test('gaps: seconds without a reading are no zeros, and a long gap counts as two seconds', async () => {
    const { G } = new Watch(world(1));
    const start = (missing) => {
        const session = $.create(G.BreathSession, []);
        for (let i = 0; i < 60; i++) session.tick(i * SECONDS, i < missing ? null : 80);
        return [session.getStart(), session.getEnd()];
    };
    assert.deepEqual([start(0), start(10), start(11)], [[80, 80], [80, 80], [0, 80]]);
    const record = $.create(G.RunRecord, []);
    const link = { friend: { statsId: () => 'f0' }, getRate: () => 120, getPace: () => 300 };
    [0, 1, 2, 60, 61].forEach((s) => record.tick(s * SECONDS, 140, [link]));
    assert.equal(record._company[0].ms, 5 * SECONDS);
});

test('alerts: counted per day, 7 and 30 days, old ones are dropped', async () => {
    const [w, a] = alone();
    a.hr = 134;
    assert.ok(await w.until(() => a.G.AlertView.isOpen(), MINUTES));
    await w.run(MINUTES);
    a.model.message = null;
    a.back();
    assert.equal(stored(a, 'alertStats').length, 3);
    assert.equal(stored(a, 'alertStats')[2], 1);
    const { AlertStats } = a.G;
    AlertStats.add(5); // still high: the same warning
    AlertStats.add(2); // good pace is none
    AlertStats.add(1);
    a.day += 7;
    AlertStats.add(1);
    AlertStats.add(4);
    AlertStats.add(3);
    open(a, 'ALERTS');
    says(a, 'HIGH PULSE', '2', '3', 'SLOW DOWN', '1', '2', '7 DAYS', '30 DAYS');
    home(a);
    a.day += 23;
    const list = AlertStats.load();
    assert.deepEqual([AlertStats.count(list, 1, 30), AlertStats.count(list, 2, 30)], [1, 2]);
    a.day += 7;
    open(a, 'ALERTS');
    says(a, 'NO ALERTS');
    for (let i = 0; i < 40; i++) { a.day++; AlertStats.add(1); }
    assert.equal(stored(a, 'alertStats').length, 90);
});

test('empty, missing, older or damaged data', async () => {
    const rows = { RUNS: 'NO RUNS YET', PULSES: 'NO PULSES YET', BREATHE: 'NOT USED YET', ALERTS: 'NO ALERTS' };
    const [, a] = alone();
    for (const [row, text] of Object.entries(rows)) {
        open(a, row);
        says(a, text);
        a.swipeUp();
        a.key();
        assert.ok(a.top().view.items);
        home(a);
    }
    for (const junk of ['7', '"x"', '[]', '[null,"a",-3]', '[1]', '[2,1,3000,900,300,[[1],[20000,600],[20000,600,2000],null,[20000,600,2000,140,150,["f0"]],[1,2,3,4,5,["f0",1,"x"]]]]', '[["f0"],[null,"3"],7]']) {
        for (const key of ['runStats', 'tapStats', 'breathStats', 'alertStats']) a.storage.set(key, junk);
        a.close();
        a.open();
        if (junk.startsWith('[2,')) assert.equal(runs(a).runs.length, 3);
        for (const row of Object.keys(rows)) { open(a, row); a.draw(); a.key(); a.draw(); home(a); }
        quick(a, 600, 2000);
        a.G.TapStats.add('f0', 0);
        a.G.AlertStats.add(1);
        assert.ok(runs(a).count >= 1);
    }
});

test('reset asks first, and leaves the resting pulse and the friends', async () => {
    const [, a] = alone({}, [['Sam', 128]]);
    quick(a, 600, 2000);
    a.G.TapStats.add('f0', 0);
    a.G.AlertStats.add(1);
    a.storage.set('breathStats', '[1,60,1,80,70]');
    a.storage.set('resting', '[1,60]');
    const keys = ['runStats', 'tapStats', 'breathStats', 'alertStats'];
    open(a, 'RESET STATS');
    assert.deepEqual(a.top().view.items.map((i) => i.label), ['KEEP', 'RESET STATS']);
    a.choose('KEEP');
    assert.ok(keys.every((k) => a.storage.has(k)));
    a.choose('RESET STATS');
    a.choose('RESET STATS');
    assert.ok(keys.every((k) => !a.storage.has(k)));
    assert.ok(a.storage.has('resting') && a.storage.has('friends'));
    a.choose('RUNS');
    says(a, 'NO RUNS YET');
});

test('longest values on both sizes: inside of the round screen, nothing over another', async () => {
    const names = ['Maximilian M', 'Wilhelmina W', 'Mia', 'Al & Jo', 'Christopher', 'Ben', 'Kim', 'Noor'];
    for (const width of [390, 454]) {
        for (const units of [0, 1]) {
            const [, a] = alone({ width }, names.map((n) => [n, 208]));
            Object.assign(a, { distanceUnits: units, paceUnits: units });
            const friends = names.flatMap((_, i) => [`f${i}`, 208, 1200]);
            const list = Array.from({ length: 20 }, (_, i) => [a.day - 365, 36754, 67900 + i, 208, 218, friends]);
            a.storage.set('runStats', JSON.stringify([12345, 12345, 98765432, 36000000, 1195, list]));
            a.storage.set('tapStats', JSON.stringify([['', 88888, 88888, 88888], ...names.map((_, i) => [`f${i}`, 8888, 8888, 8888])]));
            a.storage.set('breathStats', JSON.stringify([12345, 9876540, 100, 21800, 20800]));
            a.storage.set('alertStats', JSON.stringify([a.day, 888, 888]));
            const check = (where) => {
                const all = written(a);
                for (const t of all) {
                    assert.ok(!t.text.endsWith('.') || /^[A-Z]/.test(t.text), `${where}: cut ${t.text}`);
                    for (const x of [t.left, t.right]) for (const y of [t.top, t.bottom]) assert.ok(Math.hypot(x - width / 2, y - width / 2) <= width / 2, `${where} ${width}: ${t.text}`);
                    for (const o of all) assert.ok(t === o || t.left >= o.right || o.left >= t.right || t.top >= o.bottom || o.top >= t.bottom, `${where} ${width}: ${t.text} over ${o.text}`);
                }
            };
            for (const row of ['RUNS', 'PULSES', 'BREATHE', 'ALERTS']) {
                open(a, row);
                for (let i = 0; i < a.top().view._pages; i++) { check(row); a.swipeUp(); }
                if (row === 'RUNS') {
                    a.key();
                    a.top().delegate.onSelect(a.top().view.items[0]);
                    assert.equal(a.top().view._pages, 3);
                    for (let i = 0; i < 3; i++) { check('result'); a.swipeUp(); }
                }
                home(a);
            }
        }
    }
});
