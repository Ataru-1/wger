// Alerts in a run, and the limits
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { Watch, world } = require('./helpers');

const SECONDS = 1000;
const ALERT_MS = 2200;

const alertKind = (w) => (w.top().view.kind === undefined ? 0 : w.top().view.kind);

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

test('menu: RUN TOGETHER is the first row, starts a run and is not there during one', async () => {
    const w = world(4);
    const a = new Watch(w).start();
    await w.run(3 * SECONDS);
    a.swipeLeft();
    assert.equal(a.top().view.items[0].label, 'RUN TOGETHER');
    a.choose('RUN TOGETHER');
    assert.equal(a.views.length, 1, 'back on the main screen');
    assert.ok(a.model.run.isActive());
    assert.ok(a.recording);
    a.swipeLeft();
    assert.ok(!a.top().view.items.some((i) => i.label === 'RUN TOGETHER'));
});
