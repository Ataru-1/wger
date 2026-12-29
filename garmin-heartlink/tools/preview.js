// Runs the watch app on a simulated watch and prints what it draws, as JSON for preview.py
'use strict';
const { Watch, world } = require('../test/helpers');

const { seeded, $ } = require('../test/watch');

const width = Number(process.argv[2] || 390);

function fresh(options = {}) {
    const w = world(5);
    const a = new Watch(w, { width, properties: { myName: 'Ana' }, ...options }).start();
    a.hr = 72;
    return [w, a];
}

//! A friend's data as if it had just arrived
function befriend(a, name, rate, route = 1) {
    const { link } = a.model;
    link.friendName = name;
    link._direct = { isActive: () => route === 1, radio: { stop() {}, failures: 0 }, tick() {}, rate, heardAt: 0, name, tapId: 0, ackId: 0 };
    link.hasFriend = true;
    link._friendHr = rate;
    link._status = 7;
    link.route = route;
    Object.defineProperty(link, '_friendAt', { get: () => a.now(), set() {} });
    link.tick = () => {};
    link.getStatus = () => (route === 0 ? 0 : 7);
}

function friends(a, names) {
    const list = names.map((name, i) => ({ id: `f${i}`, name, root: '00'.repeat(32), serverRoot: '00'.repeat(32), room: `${i}abcdef`.repeat(4) }));
    a.storage.set('friends', JSON.stringify(list));
    a.storage.set('activeFriend', '"f0"');
}

function resting(a, value) {
    const random = seeded(3);
    const log = [];
    for (let i = 0; i < 42; i++) {
        if (random() < 0.15) continue;
        log.push(a.day - 41 + i, Math.round(value(i) + random() * 3 - 1.5));
    }
    a.storage.set('resting', JSON.stringify(log));
}

async function main() {
    const sheets = { main: [], friends: [], health: [], menus: [] };
    const shot = (sheet, caption, a) => sheets[sheet].push({ caption, draws: a.draw() });
    const beat = (a, engine, frame) => { a.model[engine].frame = frame; };

    // Main
    let [w, a] = fresh();
    befriend(a, 'Sam', 84);
    await w.run(3000);
    beat(a, 'myBeat', 0);
    shot('main', 'My pulse', a);
    beat(a, 'myBeat', 2);
    shot('main', 'My heart beats', a);
    a.model.startEffect(1);
    await w.run(550);
    beat(a, 'myBeat', 0);
    a.model.showNotice(a.api().Rez.Strings.Sending);
    shot('main', 'I send a pulse', a);
    a.model._notice = null;
    a.model.play(new $.Dict([['hr', 84]]), a.now());
    await w.run(550);
    beat(a, 'friendBeat', 0);
    shot('main', 'My friend sends one', a);
    [w, a] = fresh();
    befriend(a, 'Maximilian', 128, 2);
    a.hr = 143;
    a.model.startRun();
    await w.run(3000);
    Object.assign(a.recording, { time: 1934000 });
    a.recording.distance = $.flt(5230);
    beat(a, 'myBeat', 2);
    beat(a, 'friendBeat', 0);
    shot('main', 'Running together', a);
    [w, a] = fresh();
    a.hr = null;
    await w.run(200);
    shot('main', 'First start', a);

    // Friends
    a.tapHeart();
    shot('friends', 'Add a friend', a);
    [w, a] = fresh();
    const b = new Watch(w, { width }).start();
    a.tapHeart();
    a.choose('SHOW CODE');
    await w.run(900);
    shot('friends', '1. Hold them close', a);
    b.tapHeart();
    b.choose('ENTER CODE');
    const [shows, enters] = [a.model.pairing.exchange, b.model.pairing.exchange];
    await w.until(() => shows.state === 1 && enters.state === 1, 1e5);
    shot('friends', '2. One shows the code', a);
    b.top().view._typed = shows.code.slice(0, 4);
    shot('friends', '3. Type it on the other', b);
    b.top().view._typed = '';
    enters.enter(shows.code);
    await w.until(() => shows.state === 2, 1e5);
    shot('friends', '4. Say yes on the first', a);
    shows.accept();
    await w.until(() => enters.state === 3, 1e5);
    shot('friends', 'Done, for good', b);
    [w, a] = fresh();
    friends(a, ['Sam', 'Maximilian', 'Al & Jo']);
    a.swipeLeft();
    a.choose('FRIENDS');
    shot('friends', 'Friend list', a);
    a.choose('Maximilian');
    shot('friends', 'One friend', a);
    a.choose('REMOVE');
    shot('friends', 'Remove: asks first', a);

    // Health
    [w, a] = fresh();
    resting(a, (i) => (i < 28 ? 63 - i / 14 : 58));
    a.swipeLeft();
    a.choose('MY HEART');
    shot('health', 'Resting pulse, 6 weeks', a);
    a.moveBar = 2;
    a.tap(195, 195);
    shot('health', 'Second page', a);
    [w, a] = fresh();
    resting(a, (i) => (i < 33 ? 0 : 60));
    a.storage.set('resting', JSON.stringify(JSON.parse(a.storage.get('resting')).filter((_, i, l) => l[i - (i % 2)] > a.day - 9)));
    a.swipeLeft();
    a.choose('MY HEART');
    shot('health', 'After the first days', a);
    [w, a] = fresh();
    a.hr = 184;
    await w.run(2000);
    const { AlertView } = a.G;
    AlertView.show(a.model, 1);
    shot('health', 'Too fast in a run', a);
    a.hr = 134;
    await w.run(1000);
    AlertView.show(a.model, 4);
    shot('health', 'High while sitting', a);
    AlertView.show(a.model, 5);
    shot('health', 'Still high after 5 min', a);
    [w, a] = fresh();
    a.swipeLeft();
    a.choose('BREATHE');
    await w.run(4700);
    shot('health', 'Breathe in: heart grows', a);
    await w.run(4600);
    shot('health', 'Breathe out: it shrinks', a);

    // Menus
    [w, a] = fresh();
    a.swipeLeft();
    shot('menus', 'Swipe left', a);
    a.top().view.focus = 4;
    shot('menus', 'Further down', a);
    a.choose('FEEL');
    shot('menus', 'What to feel', a);
    [w, a] = fresh();
    a.swipeLeft();
    a.choose('ALERTS');
    shot('menus', 'Alerts', a);
    a.choose('RUN LIMIT');
    shot('menus', 'Run limit', a);
    [w, a] = fresh();
    a.key();
    a.key();
    shot('menus', 'Run paused', a);
    process.stdout.write(JSON.stringify({ width, sheets }));
}

main().catch((e) => { console.error(e); process.exit(1); });
