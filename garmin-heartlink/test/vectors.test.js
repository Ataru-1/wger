// The watch code gives the same results as model.py
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { World, Watch, seeded, $ } = require('./watch');
const vectors = require('./vectors.json');

const hex = (s) => $.Bytes.from(Buffer.from(s, 'hex'));
const { G } = new Watch(new World({ random: seeded(1) }));

test('keys from a shared code', () => {
    for (const v of vectors.codes) {
        const secret = G.Keys.fromCode(v.code);
        const root = G.Keys.radioRoot(secret);
        assert.equal(G.Keys.toHex(root), v.root);
        assert.equal(G.Keys.serverRoom(secret), v.room);
        assert.equal(G.Keys.channelNumber(root), v.channel);
        assert.ok(G.PhoneSettings.isCodeValid(v.room), 'the server accepts the room');
    }
});

test('packets', () => {
    for (const v of vectors.packets) {
        const [sender, receiver] = [v.sender, v.receiver].map((salt) => $.create(G.DirectSession, [hex(v.root), hex(salt)]));
        receiver.open(sender.hello());
        sender.open(receiver.hello());
        sender._counter = v.counter;
        const packet = sender.seal(v.message);
        assert.equal(Buffer.from(packet).toString('hex'), v.packet);
        assert.equal(receiver.open(packet), v.message);
    }
});

test('resting heart rate trend', () => {
    const kinds = ['needs', 'steady', 'lower', 'higher'];
    for (const v of vectors.trends) {
        const [kind, value] = G.HeartLog.trend(v.log, v.today);
        assert.deepEqual([kinds[kind], value], v.is, v.name);
    }
});

test('high heart rate alerts', () => {
    const kinds = ['none', 'slow down', 'good pace', 'ease off', 'rest', 'help'];
    for (const v of vectors.alerts) {
        const guard = $.create(G.HeartGuard, []);
        const alerts = [];
        const start = 2 ** 31 - 100000; // the clock of the watch overflows on the way
        let now = -1;
        let movedAt = -1e6;
        for (const [seconds, rate, running, moving] of v.phases) {
            for (let i = 0; i < seconds; i++) {
                now++;
                if (moving) movedAt = now;
                const kind = guard.tick((start + now * 1000) | 0, rate, running, v.limit, (start + movedAt * 1000) | 0);
                if (kind) alerts.push([now, kinds[kind]]);
            }
        }
        assert.deepEqual(alerts, v.is, v.name);
    }
});
