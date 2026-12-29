// The smaller parts, in the real watch code
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world, pair } = require('./helpers');

const SECONDS = 1000;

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
