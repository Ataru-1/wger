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

//! What a watch knows about its friend, by the friend's name or the one on the screen
function linkTo(watch, name) {
    const { link } = watch.model;
    return name ? link.friends.find((f) => f.friend.name === name) : link.viewed;
}
const route = (watch, name) => (linkTo(watch, name) ? linkTo(watch, name).route : 0);
//! Live pulse of a friend, null if there is none
const rateOf = (watch, name) => { const f = linkTo(watch, name); return f ? f.getRate() : null; };
const nameOf = (watch) => (linkTo(watch) ? linkTo(watch).friend.name : '');
const friendRate = (watch) => watch.model.getFriendRate();

//! Counts how often a friend's pulse starts to play
function countPlays(watch) {
    const played = [];
    const { link } = watch.model;
    const take = link.takePulse;
    link.takePulse = function () {
        const pulse = take.call(this);
        if (pulse) played.push(pulse.hr);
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

//! Friends whose data has just arrived, without other watches: [name, rate or null, extra fields]
function befriend(a, list) {
    const stored = list.map(([name, , extra], i) => ({ id: `f${i}`, name, root: '00'.repeat(32), serverRoot: '00'.repeat(32), room: `${i}abcdef0`.repeat(4), number: i + 1, paused: false, ...extra }));
    a.storage.set('friends', JSON.stringify(stored));
    a.model.link.refresh();
    a.model.link.friends.forEach((f, i) => {
        Object.assign(f, { _hr: list[i][1], isKnown: true });
        Object.defineProperty(f, '_at', { get: () => a.now(), set() {} });
        Object.defineProperty(f, 'heardAt', { get: () => a.now(), set() {} });
    });
}

//! Watches that are friends already. people: { name: rate }, pairs: [['Ana', 'Bo'], ...], in this order
function circle(w, people, pairs, { url = '', watch = {} } = {}) {
    const lists = Object.fromEntries(Object.keys(people).map((name) => [name, []]));
    const hex = (n) => Array.from({ length: n }, () => Math.floor(w.random() * 256).toString(16).padStart(2, '0')).join('');
    const numbers = Object.fromEntries(Object.keys(people).map((name, i) => [name, 1000 + i]));
    for (const [a, b] of pairs) {
        const keys = { root: hex(32), serverRoot: hex(32), room: hex(16) };
        lists[a].push({ ...keys, id: hex(4), name: b, number: numbers[b], paused: false });
        lists[b].push({ ...keys, id: hex(4), name: a, number: numbers[a], paused: false });
    }
    return Object.entries(people).map(([name, rate]) => {
        const storage = new Map([['friends', JSON.stringify(lists[name])], ['radioNumber', String(numbers[name])]]);
        const made = new Watch(w, { ...watch, storage, properties: { myName: name, serverUrl: url } }).start();
        made.hr = rate;
        return made;
    });
}

//! Choose in the menu whose heart to see
function view(watch, name) {
    watch.swipeLeft();
    watch.choose('FRIENDS');
    watch.choose(name);
    watch.choose('VIEW HEART');
}

//! The row in the friend menu that pauses or resumes sharing
function toggleSharing(watch, name) {
    watch.swipeLeft();
    watch.choose('FRIENDS');
    watch.choose(name);
    watch.choose('MY PULSE');
    const { value } = watch.top().view.items[1];
    watch.back();
    return value;
}

function removeFriend(watch, name) {
    watch.swipeLeft();
    watch.choose('FRIENDS');
    watch.choose(name);
    watch.choose('REMOVE');
    watch.choose('REMOVE');
}

//! A world with the real server, stopped after the test. requested: what it was asked and answered
function online(t, seed) {
    const relay = new Relay();
    t.after(() => relay.stop());
    const w = world(seed, { relay });
    w.requested = [];
    const { sync } = relay;
    relay.sync = function (now, body) {
        if (body) w.requested.push({ at: w.time, ...body });
        return sync.call(this, now, body).then((answer) => { if (body) w.requested.push({ answer }); return answer; });
    };
    return w;
}
const idOf = (watch) => JSON.parse(watch.storage.get('deviceId'));
const requestsOf = (w, watch) => w.requested.filter((r) => r.id === idOf(watch));

//! Seconds in which a watch had no pulse of somebody
async function gaps(w, seconds, pairs) {
    const count = pairs.map(() => 0);
    for (let i = 0; i < seconds; i++) {
        await w.run(1000);
        pairs.forEach(([watch, name], k) => { if (rateOf(watch, name) === null) count[k]++; });
    }
    return count;
}

//! Vibrations that begin before the last one has ended
const overlaps = (watch) => watch.vibes.filter((v, i, all) => i > 0 && all[i - 1].at + all[i - 1].ms > v.at);
const messageOf = (watch) => (watch.model.message ? watch.model.message.from.friend.name : null);

const bothDirect = (a, b) => () => route(a) === DIRECT && route(b) === DIRECT;

module.exports = { World, Watch, Relay, DIRECT, PHONE, URL, world, type, openPairing, pair, route, friendRate, linkTo, rateOf, nameOf, countPlays, paired, bothDirect, befriend, circle, view, toggleSharing, removeFriend, overlaps, messageOf, online, idOf, requestsOf, gaps };
