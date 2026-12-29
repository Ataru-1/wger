// The longest friend list: eight, over the server and by radio
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { URL, circle, rateOf, friendRate, countPlays, messageOf, online, idOf } = require('./helpers');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

test('eight friends: few and small requests, everybody up to date, eight taps at once', async (t) => {
    const w = online(t, 3);
    w.near = false;
    const names = Array.from({ length: 8 }, (_, i) => `F${i}`);
    const [a, ...others] = circle(w, Object.fromEntries([['Ana', 71], ...names.map((n, i) => [n, 80 + i])]), names.map((n) => ['Ana', n]), { url: URL });
    assert.ok(await w.until(() => names.every((n) => rateOf(a, n) !== null) && others.every((x) => friendRate(x) === 71), 2 * MINUTES));
    const from = w.requested.length;
    let missing = 0;
    for (let i = 0; i < 60; i++) {
        await w.run(SECONDS);
        missing += names.filter((n) => rateOf(a, n) === null).length + others.filter((x) => friendRate(x) === null).length;
    }
    assert.equal(missing, 0);
    const requests = w.requested.slice(from).filter((r) => r.id === idOf(a));
    assert.ok(requests.length <= 25, `${requests.length} requests in a minute`);
    assert.ok(requests.every((r) => r.mail.length === 4 && JSON.stringify({ id: r.id, mail: r.mail }).length < 700));
    assert.ok(w.requested.filter((r) => r.answer).every((r) => r.answer[0] === 200 && JSON.stringify(r.answer[1]).length < 600));

    const plays = countPlays(a);
    others.forEach((x) => x.tapHeart());
    const shown = new Set();
    for (let i = 0; i < 80; i++) { await w.run(SECONDS); if (messageOf(a)) shown.add(messageOf(a)); }
    assert.deepEqual(plays.sort(), names.map((_, i) => 80 + i));
    assert.equal(shown.size, 8);
    assert.equal(a.model.playing, null, 'all over after 80 seconds');
});
