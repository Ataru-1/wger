// For the tests of sharing while the app is closed
'use strict';
const assert = require('node:assert');
const { circle, online, linkTo, rateOf, URL } = require('./helpers');

const SECONDS = 1000;
const MINUTES = 60 * SECONDS;

const switchOn = (a) => { a.swipeLeft(); a.choose('SHARING'); a.tap(195, 195); a.back(); };
const switchOff = (a) => { a.swipeLeft(); a.choose('SHARING'); a.back(); };
const age = (a, name) => linkTo(a, name).getClosedAge();
const from = (w, a) => w.later.filter((r) => r.from === a);
const PULSE = (name) => `${name} sent you a heart pulse`;

//! Ana and Bo far apart. Both have the option on unless said otherwise.
async function two(t, seed, { ana = true, bo = true } = {}) {
    const w = online(t, seed);
    w.near = false;
    w.drawMs = 5000;
    const [a, b] = circle(w, { Ana: 71, Bo: 92 }, [['Ana', 'Bo']], { url: URL });
    if (ana) switchOn(a);
    if (bo) switchOn(b);
    assert.ok(await w.until(() => rateOf(a) === 92 && rateOf(b) === 71, MINUTES));
    await w.run(70 * SECONDS);
    return [w, a, b];
}

module.exports = { SECONDS, MINUTES, switchOn, switchOff, age, from, PULSE, two };
