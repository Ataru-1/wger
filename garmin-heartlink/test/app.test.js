// Alerts, vibration, menus and the smaller parts, in the real watch code
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world, pair } = require('./helpers');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;
const ALERT_MS = 2200;

const alertKind = (w) => (w.top().view.kind === undefined ? 0 : w.top().view.kind);

test('high rate at rest: alert, breathing, later the safety message', async () => {
    const w = world(1);
    const a = new Watch(w).start();
    await w.run(30 * SECONDS);
    a.profile.sleepTime = null;
    a.model._movedAt -= 10 * MINUTES;
    a.hr = 140;
    assert.ok(await w.until(() => alertKind(a) === 4, 40 * SECONDS));
    a.tap(195, 195);
    assert.ok(a.model.isBreathing);
    const before = a.vibes.length;
    await w.run(59 * SECONDS);
    const cues = a.vibes.slice(before);
    assert.equal(cues.length, 12, '6 breaths a minute, and no heartbeat vibration in between');
    assert.ok(await w.until(() => alertKind(a) === 5, 6 * MINUTES));
    const words = a.draw().filter((d) => d[0] === 'text').map((d) => d[4]).join(' ');
    assert.match(words, /Chest pain, fainting or trouble breathing\? Call emergency services now\./);
    a.back();
    a.back();
    assert.equal(a.views.length, 1);
    await w.run(20 * MINUTES);
    assert.equal(a.views.length, 1, 'said once');
});

test('run: slow down, then good pace. Other vibration waits.', async () => {
    const w = world(2);
    const a = new Watch(w).start();
    await w.run(3 * SECONDS);
    a.key();
    a.model.setFeel(0);
    a.hr = 180;
    assert.ok(await w.until(() => alertKind(a) === 1, 40 * SECONDS));
    const alert = a.vibes[a.vibes.length - 1];
    assert.equal(alert.ms, ALERT_MS);
    await w.run(20 * SECONDS);
    assert.equal(alertKind(a), 0, 'closes by itself');
    assert.ok(a.vibes.filter((v) => v !== alert).every((v) => v.at + v.ms <= alert.at || v.at >= alert.at + ALERT_MS));
    a.hr = 160;
    assert.ok(await w.until(() => a.status() === 'GOOD PACE!', 20 * SECONDS));
    a.key();
    assert.deepEqual(a.top().view.items.map((i) => i.label), ['GO ON', 'SAVE RUN', 'DELETE RUN']);
    a.choose('DELETE RUN');
    assert.equal(a.top().view.items[0].label, 'KEEP');
    a.back();
    a.choose('DELETE RUN');
    a.choose('DELETE RUN');
    assert.equal(a.saved, false);
    assert.equal(a.views.length, 1);
});

test('limits: from the zones, a default without zones, changed and switched off in the menu', async () => {
    const w = world(3);
    const a = new Watch(w).start();
    assert.equal(a.model.getLimit(true), 172);
    a.stop();
    const b = new Watch(w, { storage: a.storage });
    b.zones = null;
    b.start();
    assert.equal(b.model.getLimit(true), 165);
    assert.equal(b.model.getLimit(false), 120);
    b.swipeLeft();
    b.choose('ALERTS');
    b.choose('REST LIMIT');
    b.choose('110');
    assert.equal(b.top().view.items[1].value, '110');
    b.choose('RUN LIMIT');
    b.choose('OFF');
    assert.equal(b.model.getLimit(true), 0);
    assert.equal(b.model.getLimit(false), 110);
});

test('move reminder: when due, once an hour, not at night, not in a run, off', async () => {
    const w = world(4);
    const a = new Watch(w).start();
    const count = async (ms) => {
        const from = a.vibes.length;
        await w.run(ms);
        return a.vibes.slice(from).filter((v) => v.steps.length === 1).length;
    };
    a.model.setFeel(2);
    assert.equal(await count(MINUTES), 0);
    a.moveBar = 2;
    a.localTime = 2 * 3600;
    assert.equal(await count(MINUTES), 0, 'asleep');
    a.localTime = 12 * 3600;
    a.dnd = true;
    assert.equal(await count(MINUTES), 0, 'do not disturb');
    a.dnd = false;
    a.key();
    assert.equal(await count(MINUTES), 0, 'running');
    a.model.run.finish(false);
    assert.equal(await count(50 * MINUTES), 1);
    a.swipeLeft();
    a.choose('ALERTS');
    a.choose('SIT TOO LONG');
    a.choose('ALWAYS');
    assert.equal(a.background, 3600);
    a.choose('SIT TOO LONG');
    a.choose('OFF');
    assert.equal(a.background, null);
    assert.equal(await count(2 * 60 * MINUTES), 0);

    const service = a.app.getServiceDelegate()[0];
    service.onTemporalEvent();
    assert.equal(a.notification, 'Time to move');
    a.notification = null;
    a.localTime = 23.5 * 3600;
    service.onTemporalEvent();
    assert.equal(a.notification, null);
});

test('one resting rate per day, and not more than 120', () => {
    const { G } = new Watch(world(5));
    let log = [];
    for (let day = 1; day <= 200; day++) {
        log = G.HeartLog.add(log, day, 70);
        log = G.HeartLog.add(log, day, 60);
    }
    assert.equal(log.length, 240);
    assert.deepEqual(log.slice(-2), [200, 60]);
    assert.ok(log.every((x, i) => i % 2 === 0 || x === 60));
});

test('no resting rate from Garmin: nothing is stored or made up', async () => {
    const w = world(6);
    const a = new Watch(w);
    a.profile = { restingHeartRate: null, averageRestingHeartRate: null, sleepTime: null, wakeTime: null, vo2maxRunning: null };
    a.start();
    await w.run(3 * SECONDS);
    assert.ok(!a.storage.has('resting'));
    a.swipeLeft();
    a.choose('MY HEART');
    a.draw();
    a.tap(195, 195);
    a.draw();
});

test('no sensor reading: no beat, no vibration, no pulse to send', async () => {
    const w = world(7);
    const a = new Watch(w).start();
    const b = new Watch(w).start();
    await pair(w, a, b);
    a.hr = null;
    await w.run(10 * SECONDS);
    const { length } = a.vibes;
    a.tapHeart();
    assert.equal(a.status(), 'NO PULSE YET');
    await w.run(10 * SECONDS);
    assert.equal(a.vibes.length, length);
});

test('every name fits, also one the pixel font cannot write', async () => {
    for (const name of ['', 'Al', 'Maximiliane W', 'Zoë', '小明', 'Иван Иванович']) {
        for (const width of [390, 454]) {
            const w = world(8);
            const a = new Watch(w, { width }).start();
            a.model.link._direct = {};
            a.model.link.friendName = name;
            a.model.link.hasFriend = true;
            a.model.link._friendHr = 200;
            a.model.link._friendAt = a.now();
            a.hr = 188;
            a.sensorOn.invoke({ heartRate: 188 });
            a.model.link.getStatus = () => 7;
            for (const running of [false, true]) {
                if (running) a.model.startRun();
                for (const d of a.draw()) {
                    const right = d[0] === 'rect' ? d[1] + d[3] : d[1] + d[3] * d[4].length * 0.21;
                    const left = d[0] === 'rect' ? d[1] : d[1] - d[3] * d[4].length * 0.21;
                    const top = d[2];
                    if (d[0] === 'rect' && d[3] === width) continue; // background
                    for (const x of [left, right]) {
                        const r = Math.hypot(x - width / 2, top - width / 2);
                        assert.ok(r <= width / 2, `${name} ${width} running ${running}: ${JSON.stringify(d)}`);
                    }
                }
            }
        }
    }
});
