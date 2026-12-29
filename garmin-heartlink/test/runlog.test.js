// RUN LOG: which runs are in it, with whom, and what its screens say
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world, befriend, circle, removeFriend, online, URL } = require('./helpers');
const { $ } = require('./watch');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

//! All texts in the pixel font with their place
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
const texts = (a) => written(a).map((t) => t.text.toUpperCase());
const says = (a, ...wanted) => { const all = texts(a); wanted.forEach((x) => assert.ok(all.includes(x), `${x} in ${all}`)); };
const stored = (a) => (a.storage.has('runLog') ? JSON.parse(a.storage.get('runLog')) : null);
const values = (a) => a.top().view.items.map((i) => i.value.toUpperCase());

function home(a) { while (a.views.length > 1) a.pop(); }
function open(a) {
    home(a);
    a.swipeLeft();
    a.choose('RUN LOG');
}
function look(a, row) { a.top().delegate.onSelect(a.top().view.items[row]); }

//! The friend's run mode is on, or off with null
function setPace(a, index, pace) {
    const link = a.model.link.friends[index];
    link._pace = pace;
    Object.defineProperty(link, '_paceAt', { configurable: true, get: () => a.now(), set() {} });
}

function runner(options = {}, friends = []) {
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
}

test('the row is below START RUN, not there during a run, and says NO RUNS YET at first', async () => {
    const [, a] = runner();
    a.swipeLeft();
    assert.deepEqual(a.top().view.items.slice(0, 3).map((i) => i.label), ['START RUN', 'RUN LOG', 'HEARTBEAT']);
    a.choose('RUN LOG');
    says(a, 'NO RUNS YET');
    a.key();
    assert.ok(a.top().view.items, 'back in the menu');
    home(a);
    a.model.startRun();
    a.swipeLeft();
    assert.ok(!a.top().view.items.some((i) => i.label === 'RUN LOG'));
});

test('alone: averages of real values without the pause, then back on the heart screen', async () => {
    const [w, a] = runner({}, [['Sam', 84]]); // Sam has the app open, but does not run
    a.hr = 140;
    a.model.startRun();
    await w.run(60 * SECONDS);
    a.hr = 160;
    await w.run(60 * SECONDS);
    a.hr = null; // the app shows the last value for 6 seconds
    await w.run(60 * SECONDS);
    a.key();
    a.hr = 90;
    await w.run(5 * MINUTES);
    a.choose('GO ON');
    a.hr = 150;
    await w.run(60 * SECONDS);
    a.recording.time = 240 * SECONDS;
    save(a, 700);
    assert.equal(a.views.length, 1, 'nothing pops up');
    assert.equal(a.status(), 'RUN SAVED');
    assert.equal(a.saved, true);
    const [[day, seconds, meters, rate, friends]] = stored(a);
    assert.deepEqual([day, seconds, meters, friends], [a.day, 240, 700, []]);
    assert.ok(Math.abs(rate - 150) <= 1, `${rate}`);
    open(a);
    const [item] = a.top().view.items;
    assert.deepEqual([item.label, item.value, item.isMine], ['0.70 KM', 'TODAY - ALONE', true]);
    assert.equal(item.heart, a.G.Palette.MINE);
    look(a, 0);
    says(a, 'TODAY', '0.70 KM', '4:00', '5:43', '/KM', `${rate}`, 'ALONE');
    a.key();
    assert.ok(a.top().view.items, 'back in the list');
});

test('no reading, no distance: "--", no zeros', async () => {
    const [w, a] = runner();
    a.hr = null;
    a.model.startRun();
    await w.run(9 * SECONDS);
    save(a);
    open(a);
    look(a, 0);
    const all = texts(a);
    assert.equal(all.filter((t) => t === '--').length, 2);
    assert.ok(all.includes('-- KM') && !all.includes('0'));
});

test('together: on both sides of the limits', () => {
    const { isTogether } = new Watch(world(1)).G.RunLog;
    for (const [seconds, run, expected] of [[59, 60, false], [60, 60, true], [60, 120, true], [60, 121, false], [149, 300, false], [150, 300, true], [299, 600, false], [299, 598, true], [300, 600, true], [300, 36000, true], [299, 36000, false]]) {
        assert.equal(isTogether(seconds, run), expected, `${seconds} of ${run}`);
    }
});

test('together: pulse and pace are needed, several friends, nothing while paused or in a gap', async () => {
    const [w, a] = runner({}, [['Sam', 128], ['Alex', 90], ['Mia', 111], ['Ben', null], ['Kim', 120]]);
    setPace(a, 0, 300);
    setPace(a, 2, 400);
    setPace(a, 3, 400); // a pace, but no pulse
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
    const [, , , , friends] = stored(a)[0];
    assert.deepEqual([friends.length, friends[0], friends[3]], [6, 'f0', 'f2']);
    assert.ok(Math.abs(friends[1] - 133) <= 1);
    // Half of the time at 5:00, half at 10:00 is 6:40 on average, not 7:30
    assert.ok(Math.abs(friends[2] - 400) <= 3, `${friends[2]}`);
    open(a);
    const [item] = a.top().view.items;
    assert.equal(item.value.toUpperCase(), 'TODAY - SAM +1');
    assert.equal(item.heart, a.G.Palette.FRIENDS[a.model.link.friends[0].friend.color]);
    look(a, 0);
    says(a, 'ME', 'SAM', 'AVG', '6:40', 'TOGETHER');
    a.swipeUp();
    says(a, 'ME', 'MIA', '111', '6:40');
    a.key();
    says(a, 'SAM');
    a.back();
    assert.ok(a.top().view.items);

    const record = $.create(a.G.RunRecord, []);
    const link = { friend: { logId: () => 'f0' }, getRate: () => 120, getPace: () => 300 };
    [0, 1, 2, 60, 61].forEach((s) => record.tick(s * SECONDS, 140, [link]));
    assert.equal(record._company[0].ms, 5 * SECONDS, 'a gap counts as two seconds');
});

test('real watches: a friend who sits does not count, one who runs does', async (t) => {
    const w = online(t, 33);
    w.near = false;
    w.drawMs = 5000;
    const [a, b, c] = circle(w, { Ana: 110, Bo: 105, Cy: 70 }, [['Ana', 'Bo'], ['Ana', 'Cy']], { url: URL });
    await w.run(30 * SECONDS);
    [a, b, c].forEach((x) => { x.speed = 2.7; }); // Cy is on a bus
    a.model.startRun();
    b.model.startRun();
    await w.run(2 * MINUTES);
    save(a, 320);
    save(b, 320);
    open(a);
    assert.deepEqual(values(a), ['TODAY - BO']);
    look(a, 0);
    says(a, 'BO', '110', '105', '6:10');
    open(b);
    assert.deepEqual(values(b), ['TODAY - ANA']);
    assert.equal(stored(c), null);
    [a, b, c].forEach((x) => x.stop());
});

test('deleted, refused and cut short: not in the log. Ended by the watch after a minute: in it.', async () => {
    const [w, a] = runner();
    a.model.startRun();
    await w.run(90 * SECONDS);
    a.key();
    a.choose('DELETE RUN');
    a.choose('DELETE RUN');
    assert.equal(a.views.length, 1);
    assert.equal(stored(a), null);

    a.model.startRun();
    a.model.run._session.save = () => false;
    save(a, 900);
    assert.equal(a.status(), 'RUN NOT SAVED');
    assert.equal(stored(a), null);

    a.model.startRun();
    await w.run(59 * SECONDS);
    a.close();
    assert.equal(stored(a), null);
    a.open();
    a.model.startRun();
    await w.run(61 * SECONDS);
    a.recording.distance = $.flt(200);
    a.close();
    a.open();
    assert.deepEqual(stored(a).map((r) => r.slice(1, 3)), [[61, 200]]);
});

test('20 runs, newest first, also after a restart. Miles.', async () => {
    const [w, a] = runner();
    for (let i = 0; i < 23; i++) {
        quick(a, 600, 2000 + 10 * i);
        assert.equal(stored(a).length, Math.min(i + 1, 20));
    }
    a.close();
    a.day += 3;
    a.open();
    await w.run(SECONDS);
    quick(a, 700, 5000);
    open(a);
    const { items } = a.top().view;
    assert.equal(items.length, 20);
    assert.deepEqual([items[0].label, items[0].value], ['5.00 KM', 'TODAY - ALONE']);
    assert.deepEqual([items[1].label, items[1].value], ['2.22 KM', '4 OCT - ALONE']);
    assert.equal(items[19].label, '2.04 KM');
    look(a, 1);
    says(a, '4 OCT', '2.22 KM', '10:00', '4:30', '/KM');
    Object.assign(a, { distanceUnits: 1, paceUnits: 1 });
    says(a, '1.38 MI', '7:15', '/MI');
    open(a);
    assert.equal(a.top().view.items[0].label, '3.11 MI');
});

test('the date is right for every day', () => {
    const { Texts } = new Watch(world(1)).G;
    const names = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
    for (let day = 20001; day < 20001 + 366 * 5; day++) {
        const date = new Date(day * 86400000);
        assert.equal(Texts.day(day), `${date.getUTCDate()} ${names[date.getUTCMonth()]}`);
    }
});

test('removed friend: the run stays, name and values are gone', async () => {
    const [w, a] = runner({}, [['Sam', 128], ['Mia', 111]]);
    const run = async () => {
        a.model.startRun();
        a.model.link.friends.forEach((_, i) => setPace(a, i, 300));
        await w.run(70 * SECONDS);
    };
    await run();
    save(a, 200);
    removeFriend(a, 'Sam');
    assert.deepEqual(stored(a)[0][4], ['', 0, 0, 'f1', 111, 300]);
    const all = [...a.storage.values()].join();
    assert.ok(!all.includes('Sam') && !all.includes('"f0"'));
    open(a);
    assert.deepEqual(values(a), ['TODAY - MIA +1']);
    look(a, 0);
    says(a, 'FRIEND', '--', 'TOGETHER');
    home(a);
    // Removed in the middle of a run
    await run();
    const id = a.model.link.friends.find((l) => l.friend.name === 'Mia').friend.id;
    a.model.removeFriend(id);
    save(a, 200);
    assert.deepEqual(stored(a).map((r) => r[4]), [['', 0, 0, '', 0, 0], ['', 0, 0]]);
    open(a);
    assert.deepEqual(values(a), ['TODAY - FRIEND', 'TODAY - FRIEND +1']);
    assert.equal(a.top().view.items[0].heart, a.G.Palette.NOBODY);
});

test('another shared code is another friend', () => {
    const a = new Watch(world(3), { properties: { pairCode: 'abcdefgh-12345678' } }).start();
    a.storage.set('runLog', JSON.stringify([[a.day, 600, 2000, 140, [a.model.link.friends[0].friend.logId(), 120, 300]]]));
    a.close();
    a.open();
    assert.equal(stored(a)[0][4][1], 120);
    a.close();
    a.properties.pairCode = 'zyxwvuts-87654321';
    a.open();
    assert.deepEqual(stored(a)[0][4], ['', 0, 0]);
});

test('damaged data does no harm', () => {
    const [, a] = runner();
    for (const [junk, count] of [['7', 0], ['"x"', 0], ['[]', 0], ['[null,"a",-3,[1]]', 0], ['[[1,2,3,4,5],[null,"a",-3,{},["f0",1,"x",2]],[20000,600,2000,140,[7,8,9]]]', 3]]) {
        a.storage.set('runLog', junk);
        a.close();
        a.open();
        open(a);
        const { items } = a.top().view;
        assert.equal(items ? items.length : 0, count, junk);
        a.draw();
        for (let i = 0; i < count; i++) { look(a, i); a.draw(); a.back(); }
        home(a);
        quick(a, 600, 2000);
        assert.equal(stored(a).length, count + 1);
    }
});

test('longest values on both sizes: names cut neatly, inside of the screen, nothing over another', () => {
    const names = ['Maximilian M', 'Wilhelmina W', 'Mia', 'Al & Jo', 'Christopher', 'Ben', 'Kim', 'Noor'];
    for (const width of [390, 454]) {
        for (const units of [0, 1]) {
            const [, a] = runner({ width }, names.map((n) => [n, 208]));
            Object.assign(a, { distanceUnits: units, paceUnits: units });
            const all = names.flatMap((_, i) => [`f${i}`, 208, 1200]);
            const day = a.day - 10; // 24 SEP
            a.storage.set('runLog', JSON.stringify([[day, 36754, 167900, 208, all], [day, 36754, 167900, 208, all.slice(0, 3)], [day, 36754, 40000, 208, []], [day, 36754, 40000, 208, ['', 0, 0]]]));
            open(a);
            assert.deepEqual(values(a), ['24 SEP - FRIEND', '24 SEP - ALONE', '24 SEP - MAXIMIL.', '24 SEP - MAXI. +7']);
            const { items } = a.top().view;
            const drawn = texts(a);
            items.forEach((item) => assert.ok(drawn.includes(item.value.toUpperCase()), `${item.value} in ${drawn}`));
            items.forEach((_, row) => {
                look(a, row);
                for (let page = 0; page < (row === 3 ? 8 : 1); page++) {
                    const shown = written(a);
                    for (const t of shown) {
                        for (const x of [t.left, t.right]) for (const y of [t.top, t.bottom]) assert.ok(Math.hypot(x - width / 2, y - width / 2) <= width / 2, `${width}: ${t.text}`);
                        for (const o of shown) assert.ok(t === o || t.left >= o.right || o.left >= t.right || t.top >= o.bottom || o.top >= t.bottom, `${width}: ${t.text} over ${o.text}`);
                    }
                    a.swipeUp();
                }
                a.back();
            });
        }
    }
});
