'use strict';
const { World, Watch, Relay, seeded } = require('./watch');

const DIRECT = 1;
const PHONE = 2;
const URL = 'https://relay.example';

function world(seed, options = {}) {
    return new World({ random: seeded(seed), ...options });
}

function type(watch, code) {
    for (const c of code) {
        const i = c === '0' ? 10 : Number(c) - 1;
        watch.tap(72 + (i % 3) * 82 + 41, 104 + Math.floor(i / 3) * 62 + 31);
    }
}

function openPairing(watch, row) {
    watch.swipeLeft();
    watch.choose('FRIENDS');
    watch.choose('ADD FRIEND');
    watch.choose(row);
    return watch.model.pairing.exchange;
}

//! Pair a and b as two people would
async function pair(w, a, b) {
    const shows = openPairing(a, 'SHOW CODE');
    const enters = openPairing(b, 'ENTER CODE');
    if (!await w.until(() => shows.state === 1 && enters.state === 1, 120000)) throw new Error('no code');
    type(b, shows.code);
    if (!await w.until(() => shows.state === 2, 60000)) throw new Error('code not accepted');
    a.tap(300, 280);
    if (!await w.until(() => enters.state === 3, 60000)) throw new Error('not saved');
    a.tap(195, 184);
    b.tap(195, 184);
    await w.run(9000);
}

const route = (watch) => watch.model.link.route;
const friendRate = (watch) => watch.model.getFriendRate();

//! Counts how often a friend's pulse starts to play
function countPlays(watch) {
    const played = [];
    const { link } = watch.model;
    const take = link.takePulse;
    link.takePulse = function () {
        const pulse = take.call(this);
        if (pulse) played.push(pulse.get('hr'));
        return pulse;
    };
    return played;
}

async function paired(w, options = {}) {
    const a = new Watch(w, { properties: { myName: 'Ana', serverUrl: options.url || '' } }).start();
    const b = new Watch(w, { properties: { myName: 'Bo', serverUrl: options.url || '' } }).start();
    a.hr = 71;
    b.hr = 92;
    await pair(w, a, b);
    return [a, b];
}

const bothDirect = (a, b) => () => route(a) === DIRECT && route(b) === DIRECT;

module.exports = { World, Watch, Relay, DIRECT, PHONE, URL, world, type, openPairing, pair, route, friendRate, countPlays, paired, bothDirect };
