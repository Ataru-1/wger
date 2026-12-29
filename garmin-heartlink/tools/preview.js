// Runs the watch app on a simulated watch and prints what it draws, as JSON for preview.py
'use strict';
const { Watch, world, befriend } = require('../test/helpers');

const { seeded, $ } = require('../test/watch');

const width = Number(process.argv[2] || 390);

function fresh(options = {}) {
    const w = world(5);
    const a = new Watch(w, { width, properties: { myName: 'Ana' }, ...options }).start();
    a.hr = 72;
    return [w, a];
}

//! A friend has just sent a pulse
function receive(a, index, rate) {
    const from = a.model.link.friends[index];
    from.pulse = $.create(a.G.Pulse, [from, rate, []]);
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
    const sheets = { main: [], friends: [], health: [], menus: [], closed: [], runlog: [] };
    const shot = (sheet, caption, a) => sheets[sheet].push({ caption, draws: a.draw() });
    const beat = (a, engine, frame) => { a.model[engine].frame = frame; };

    // Main
    let [w, a] = fresh();
    befriend(a, [['Sam', 84, { color: 0 }], ['Alex', 97, { color: 3 }]]);
    await w.run(3000);
    beat(a, 'myBeat', 0);
    shot('main', 'My pulse', a);
    beat(a, 'myBeat', 2);
    shot('main', 'My heart beats', a);
    a.swipeUp();
    beat(a, 'myBeat', 0);
    beat(a, 'friendBeat', 2);
    shot('main', 'Swipe up: both hearts', a);
    a.tapHeart();
    await w.run(550);
    beat(a, 'myBeat', 0);
    beat(a, 'friendBeat', 0);
    shot('main', 'I send a pulse', a);
    receive(a, 1, 97);
    await w.run(1500);
    beat(a, 'pulseBeat', 2);
    shot('main', 'Another friend sends one', a);
    a.tap(195, 195);
    beat(a, 'pulseBeat', 0);
    shot('main', 'Tap: one back to Alex', a);
    [w, a] = fresh();
    befriend(a, [['Maximilian', 128, { color: 1 }], ['Alex', 97, { color: 5 }]]);
    a.hr = 143;
    a.model.startRun();
    await w.run(3000);
    Object.assign(a.recording, { time: 1934000 });
    a.recording.distance = $.flt(5230);
    a.speed = 2.7;
    Object.assign(a.model.link.viewed, { _pace: 385 });
    Object.defineProperty(a.model.link.viewed, '_paceAt', { get: () => a.now(), set() {} });
    await w.run(4000);
    a.recording.time = 1934000;
    beat(a, 'myBeat', 2);
    beat(a, 'friendBeat', 0);
    shot('main', 'Running together', a);
    receive(a, 1, 97);
    await w.run(1500);
    a.recording.time = 1936000;
    beat(a, 'myBeat', 0);
    shot('main', 'A pulse during a run', a);
    [w, a] = fresh();
    a.hr = 143;
    a.model.startRun();
    a.speed = 2.7;
    await w.run(4000);
    Object.assign(a.recording, { time: 1934000, distance: $.flt(5230) });
    beat(a, 'myBeat', 2);
    shot('main', 'Running alone', a);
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
    befriend(a, [['Sam', 84, { color: 0 }], ['Maximilian', 132, { color: 1 }], ['Al & Jo', null, { color: 2 }], ['Alex', 97, { color: 3, paused: true }], ['Mia', 88, { color: 4 }], ['Noor', 76, { color: 5 }], ['Ben', 91, { color: 6 }], ['Kim', 103, { color: 7 }]]);
    a.swipeLeft();
    a.choose('FRIENDS');
    shot('friends', 'Friends, live', a);
    a.top().view.focus = 3;
    shot('friends', 'Alex gets no pulse', a);
    a.top().view.focus = 6;
    shot('friends', 'Further down', a);
    a.choose('Maximilian');
    shot('friends', 'One friend', a);
    a.choose('REMOVE');
    shot('friends', 'Remove: asks first', a);
    // Not a screen of the app: its hearts side by side
    const { HeartArt, Palette, Pixel, Screen } = a.G;
    const colors = [...Palette.FRIENDS.slice(0, 4), Palette.MINE, ...Palette.FRIENDS.slice(4)];
    a.push({ onUpdate: (dc) => colors.forEach((c, i) => {
        const [x, y] = [195 + (i % 3 - 1) * 92, 195 + (Math.floor(i / 3) - 1) * 88].map((v) => Screen.px(dc, v));
        HeartArt.draw(dc, x, y, 4, 4, c, c !== Palette.MINE);
        Pixel.writeOutlined(dc, x, y - 2, 60, 4, String(70 + 11 * i), 0xffffff);
    }) }, null);
    shot('friends', 'All eight, me in the middle', a);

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
    shot('menus', 'Start button or swipe left', a);
    a.top().view.focus = 7;
    shot('menus', 'Further down', a);
    a.top().view.focus = 2;
    shot('menus', 'Vibration', a);
    a.choose('HEARTBEAT');
    shot('menus', 'Whose heartbeat', a);
    [w, a] = fresh();
    befriend(a, [['Sam', 84, { color: 0 }]]);
    await w.run(1000);
    a.swipeLeft();
    a.choose('BUZZING');
    a.top().view.focus = 3;
    shot('menus', 'One tap: silent', a);
    a.back();
    beat(a, 'myBeat', 0);
    shot('menus', 'Small sign at the top', a);
    [w, a] = fresh();
    a.swipeLeft();
    a.choose('ALERTS');
    shot('menus', 'Alerts', a);
    a.choose('RUN LIMIT');
    shot('menus', 'Run limit', a);
    [w, a] = fresh();
    a.startRun();
    Object.assign(a.recording, { time: 1934000, distance: $.flt(5230) });
    a.key();
    shot('menus', 'Run paused', a);

    // Sharing while closed
    [w, a] = fresh({ properties: { myName: 'Ana', serverUrl: 'https://relay.example' } });
    befriend(a, [['Sam', 72, { color: 0 }], ['Maximilian', 132, { color: 1 }], ['Mia', 58, { color: 5 }]]);
    const asleep = (index, rate, minutes) => {
        const f = a.model.link.friends[index];
        f.isKnown = false;
        Object.assign(f.closed, { rate, rateAt: a.seconds() - 60 * minutes, isOn: true, sentAt: a.seconds() });
    };
    asleep(0, 72, 5);
    asleep(2, 58, 11);
    await w.run(3000);
    a.swipeLeft();
    a.top().view.focus = 8;
    shot('closed', 'The switch', a);
    a.choose('SHARING');
    shot('closed', 'Explained before it is on', a);
    a.back();
    a.back();
    beat(a, 'myBeat', 0);
    shot('closed', "Sam's app is closed", a);
    a.swipeUp();
    shot('closed', 'Both hearts', a);
    a.swipeLeft();
    a.choose('FRIENDS');
    shot('closed', 'In the friend list', a);
    // Garmin draws this, and nobody here has seen it: only the words are ours
    a.push({ onUpdate: (dc) => {
        a.G.Screen.clear(dc);
        const line = (y, text) => { dc.setColor(0xffffff, 0); dc.drawText(width / 2, (y * width) / 390, 'tiny', text, 5); };
        line(120, 'Heart Link');
        line(180, 'Sam');
        line(215, 'sent you a heart pulse');
    } }, null);
    shot('closed', "Notification (Garmin's look will differ)", a);

    // Run log. The numbers are examples, stored as the app does it.
    [w, a] = fresh();
    befriend(a, [['Sam', 84, { color: 0 }], ['Maximilian', 132, { color: 1 }], ['Mia', 88, { color: 4 }]]);
    a.swipeLeft();
    a.top().view.focus = 1;
    shot('runlog', 'Below START RUN', a);
    a.choose('RUN LOG');
    shot('runlog', 'Empty', a);
    a.back();
    a.back();
    a.storage.set('runLog', JSON.stringify([
        [a.day - 30, 1500, 4210, 139, ['', 0, 0]], [a.day - 24, 2870, 8100, 144, []], [a.day - 9, 2646, 7050, 139, ['f1', 141, 379]],
        [a.day - 6, 2210, 6020, 141, ['f0', 133, 368, 'f1', 141, 365, 'f2', 129, 371]],
        [a.day - 3, 1793, 5010, 142, ['f0', 137, 366]], [a.day, 1934, 5230, 143, []]]));
    a.swipeLeft();
    a.choose('RUN LOG');
    shot('runlog', 'Newest first', a);
    a.top().view.focus = 3;
    shot('runlog', 'Further down', a);
    const look = (row, caption, swipes = 0) => {
        a.top().delegate.onSelect(a.top().view.items[row]);
        for (let i = 0; i < swipes; i++) a.swipeUp();
        shot('runlog', caption, a);
        a.back();
    };
    look(0, 'A run alone');
    look(1, 'A run with Sam');
    look(2, 'With three: the first');
    look(2, 'Swipe up: the next', 1);
    look(5, 'With a removed friend');
    process.stdout.write(JSON.stringify({ width, sheets }));
}

main().catch((e) => { console.error(e); process.exit(1); });
