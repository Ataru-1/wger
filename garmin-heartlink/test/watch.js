// A world with watches in it: time, radio, phone, storage, sensors, screen
'use strict';
const crypto = require('crypto');
const { spawn } = require('child_process');
const path = require('path');
const readline = require('readline');
const $ = require('./runtime');
const { load } = require('./translate');
const { Base, Bytes, Dict, WatchError } = $;

const toJson = (v) => (v instanceof Dict ? Object.fromEntries(v.entries().map(([k, x]) => [k, toJson(x)])) : Array.isArray(v) ? v.map(toJson) : v);
const fromJson = (v) => (Array.isArray(v) ? v.map(fromJson) : v && typeof v === 'object' ? new Dict(Object.entries(v).map(([k, x]) => [k, fromJson(x)])) : v);

//! The real server.py, with our clock
class Relay {
    constructor() {
        this.process = spawn('python3', ['-B', path.join(__dirname, 'relay_bridge.py')], { stdio: ['pipe', 'pipe', 'inherit'] });
        this.waiting = [];
        this.seen = [];
        readline.createInterface(this.process.stdout).on('line', (l) => this.waiting.shift()(JSON.parse(l)));
    }
    sync(now, body, later = false) {
        if (body) this.seen.push(body);
        return new Promise((done) => { this.waiting.push(done); this.process.stdin.write(`${JSON.stringify([now, body, later])}\n`); });
    }
    //! The mailboxes for closed apps
    later(now, body) { return Relay.prototype.sync.call(this, now, body, true); }
    //! Everything the server holds in memory, as text
    async memory() { return this.sync(0, null); }
    stop() { this.process.kill(); }
}

class World {
    //! random: a function like Math.random. Tests use a seeded one and print the seed.
    constructor({ random = Math.random, relay = null, edit = null } = {}) {
        this.time = 0;
        this.random = random;
        this.loss = 0;           // share of radio packets that get lost
        this.near = true;        // the watches are in radio range
        this.canHear = () => true; // (listener, sender) => boolean, for single pairs
        this.channels = [];
        this.air = [];           // every packet ever sent, for the eavesdropper
        this.relay = relay;
        this.online = true;
        this.answer = null;      // (watch, data) => data: a server that lies
        this.requestMs = 700;
        this.later = [];         // requests to the mailboxes for closed apps
        this.answerLater = null; // the same as answer, for those
        this.edit = edit;
        this.drawMs = 0;         // at least so long between two pictures, to save time in long tests
        this.watches = [];
        this.jobs = [];
    }

    async run(ms) {
        const end = this.time + ms;
        while (this.time < end) {
            this.time += 10;
            for (const c of [...this.channels]) c.step(this.time);
            for (const w of this.watches) w.step(this.time);
            const due = this.jobs.filter((j) => j.at <= this.time);
            this.jobs = this.jobs.filter((j) => j.at > this.time);
            for (const j of due) await j.run();
        }
    }

    async until(test, ms) {
        const end = this.time + ms;
        while (!test()) {
            if (this.time >= end) return false;
            await this.run(50);
        }
        return true;
    }
}

let nextChannel = 1;

class Watch {
    constructor(world, { width = 390, storage = new Map(), properties = {}, ant = true } = {}) {
        Object.assign(this, { world, width, storage, ant });
        this.properties = { serverUrl: '', pairCode: '', myName: '', ...properties };
        // Each watch has its own clock, and it may be close to the 32 bit overflow
        this.clockOffset = Math.floor(world.random() * 4e9);
        this.phone = true;
        this.hr = 60;
        this.beats = null;
        this.steps = 100;
        this.speed = null; // meters per second, null = no GPS
        this.distanceUnits = 0;
        this.paceUnits = 0;
        this.moveBar = 0;
        this.dnd = false;
        this.localTime = 12 * 3600;
        this.day = 20000;
        this.profile = { restingHeartRate: 58, averageRestingHeartRate: 60, sleepTime: 23 * 3600, wakeTime: 7 * 3600, vo2maxRunning: 47 };
        this.zones = [100, 120, 140, 155, 172, 190];
        this.vibes = [];
        this.views = [];
        this.notifications = [];
        this.drawAt = 0;
        this.clockError = 0;     // seconds
        this.recording = null;
        this.draws = [];
        this.requests = 0;
        this.maxChannels = 8;
        world.watches.push(this);
        this.G = load(world.edit)($, this.api());
    }

    //! Leave the app, but keep the watch on
    close() {
        this.app.onStop(null);
        if (this.timer || this.sensorOn || this.world.channels.some((c) => c.watch === this)) throw new Error('something is still on');
        this.views = [];
        this.isOpen = false;
        return this;
    }

    //! Open it again: new memory, the same storage
    open() {
        this.G = load(this.world.edit)($, this.api());
        return this.start();
    }

    //! Garmin starts the background part. Only what the source marks as (:background) is there.
    runBackground() {
        const api = this.api();
        for (const name of ['WatchUi', 'Timer', 'Attention', 'Sensor', 'Ant', 'Position', 'ActivityRecording', 'Graphics', 'Rez', 'Activity']) delete api[name];
        const G = load(this.world.edit, true)($, api);
        const app = $.create(G.HeartLinkApp, []);
        app.onStart(null);
        this.backgroundRuns = (this.backgroundRuns || 0) + 1;
        this.backgroundDone = false;
        this.backgroundApp = app;
        app.getServiceDelegate()[0].onTemporalEvent();
    }

    start() {
        this.isOpen = true;
        this.app = $.create(this.G.HeartLinkApp, []);
        this.app.onStart(null);
        const [view, delegate] = this.app.getInitialView();
        this.model = this.app._model;
        this.push(view, delegate);
        return this;
    }

    //! Leave the app. Storage stays.
    stop() {
        this.app.onStop(null);
        this.world.watches = this.world.watches.filter((w) => w !== this);
        const open = this.world.channels.filter((c) => c.watch === this);
        if (open.length) throw new Error(`${open.length} ANT channels not released`);
        if (this.timer || this.sensorOn) throw new Error('timer or sensor still on');
    }

    //! Time of day, as this watch knows it
    seconds() { return this.day * 86400 + this.localTime + Math.floor(this.world.time / 1000) + this.clockError; }

    now() { return (this.world.time + this.clockOffset) | 0; }

    step(time) {
        if (this.background && time >= this.eventAt) { this.eventAt += this.background * 1000; this.runBackground(); }
        if (this.timer && time >= this.timer.at) { this.timer.at += this.timer.period; this.timer.method.invoke(); }
        if (this.sensorOn && time % 1000 === 0) {
            this.sensorOn.invoke({ heartRate: this.hr });
            if (this.beatsOn && this.beats) this.beatsOn.invoke({ heartRateData: { heartBeatIntervals: this.beats } });
        }
        if (this.dirty && this.isOpen && time >= this.drawAt) {
            this.drawAt = time + this.world.drawMs;
            // Letter by letter takes most of the time of a test, so only an explicit draw() does that
            this.dirty = false;
            const { drawBits } = this.G.Pixel;
            this.G.Pixel.drawBits = () => {};
            this.draw();
            this.G.Pixel.drawBits = drawBits;
        }
    }

    // --- screen ---
    top() { return this.views[this.views.length - 1]; }
    push(view, delegate) {
        const old = this.top();
        if (old && old.view.onHide) old.view.onHide();
        this.views.push({ view, delegate });
        if (view.onLayout) view.onLayout(new Dc(this, []));
        if (view.onShow) view.onShow();
        this.dirty = true;
    }
    switchTo(view, delegate) {
        const old = this.views.pop();
        if (!this.views.length) throw new Error('the first view was replaced');
        if (old.view.onHide) old.view.onHide();
        this.views.push({ view, delegate });
        if (view.onLayout) view.onLayout(new Dc(this, []));
        if (view.onShow) view.onShow();
        this.dirty = true;
    }
    pop() {
        if (this.views.length < 2) throw new Error('nothing to pop');
        const { view } = this.views.pop();
        if (view.onHide) view.onHide();
        const now = this.top().view;
        if (now.onShow) now.onShow();
        this.dirty = true;
    }
    draw() {
        const { view } = this.top();
        const out = [];
        if (view.items) view.render(new Dc(this, out), this);
        else if (view.onUpdate) view.onUpdate(new Dc(this, out));
        this.draws = out;
        this.frames = (this.frames || 0) + 1;
        return out;
    }
    tap(x, y) { this.top().delegate.onTap({ getCoordinates: () => [Math.round(x * this.width / 390), Math.round(y * this.width / 390)] }); }
    tapHeart() { this.tap(195, 184); }
    //! The start button, as fast as the test likes
    press() {
        const { view, delegate } = this.top();
        if (view.items) delegate.onSelect(view.items[view.focus || 0]);
        else if (delegate.onKey) delegate.onKey({ getKey: () => 4 });
        else delegate.onSelect();
    }
    //! The guard against double presses is over
    wait() { this.G.Press._at = null; }
    key() { this.wait(); this.press(); }
    //! The way of a user
    startRun() { this.key(); this.choose('START RUN'); }
    swipeUp() { return this.top().delegate.onNextPage(); }
    swipeDown() { return this.top().delegate.onPreviousPage(); }
    swipeLeft() { this.wait(); this.top().delegate.onActionMenu(); }
    back() { return this.top().delegate.onBack(); }
    //! Choose a menu row by its text
    choose(label) {
        const { view, delegate } = this.top();
        if (!view.items) throw new Error('no menu is open');
        const item = view.items.find((i) => i.label === label);
        if (!item) throw new Error(`no row ${label} in ${view.items.map((i) => i.label)}`);
        this.wait();
        delegate.onSelect(item);
    }
    //! What the main screen says in its lowest line
    status() { return this.model.getStatusText(); }
    //! What is drawn in Garmin.s font
    texts() { return this.draw().filter((d) => d[0] === 'text').map((d) => d[4]); }
    string(id) { return strings()[id.res]; }

    api() {
        const w = this;
        const world = this.world;
        const plain = (o) => o;
        const G = {};
        G.Toybox = { Notifications: {} };
        G.Lang = { Exception: WatchError, format: (text, values) => text.replace(/\$(\d)\$/g, (_, i) => { if (typeof values[i - 1] !== 'string') throw new Error('format'); return values[i - 1]; }) };
        G.Rez = { Strings: new Proxy({}, { get: (_, id) => { if (!(id in strings())) throw new Error(`no string ${String(id)}`); return (resources[id] = resources[id] || { res: id }); }, has: () => true }) };
        G.System = {
            getTimer: () => w.now(),
            getClockTime: () => ({ hour: Math.floor(w.localTime / 3600), min: Math.floor(w.localTime / 60) % 60, timeZoneOffset: 0 }),
            getDeviceSettings: () => ({ phoneConnected: w.phone, distanceUnits: w.distanceUnits, paceUnits: w.paceUnits, doNotDisturb: w.dnd, screenWidth: w.width, screenHeight: w.width }),
            UNIT_STATUTE: 1,
            ServiceDelegate: class extends Base { initialize() {} },
        };
        G.Application = {
            AppBase: class extends Base { initialize() {} },
            Storage: {
                getValue: (k) => (w.storage.has(k) ? fromJson(JSON.parse(w.storage.get(k))) : null),
                setValue: (k, v) => { w.storage.set(k, JSON.stringify(toJson(v))); },
                deleteValue: (k) => { w.storage.delete(k); },
            },
            Properties: { getValue: (k) => w.properties[k] },
        };
        G.Timer = { Timer: class extends Base {
            initialize() {}
            start(method, period, repeat) { if (period < 50 || !repeat) throw new Error('timer'); w.timer = { method, period, at: world.time + period }; }
            stop() { w.timer = null; }
        } };
        G.Attention = {
            VibeProfile: class extends Base { initialize(strength, length) { Object.assign(this, { strength, length }); } },
            vibrate: (list) => {
                if (list.length > 8) throw new Error('too many vibration steps');
                w.vibes.push({ at: world.time, ms: list.reduce((s, p) => s + p.length, 0), steps: list.map((p) => [p.strength, p.length]) });
            },
            backlight: plain,
        };
        G.Sensor = {
            SENSOR_HEARTRATE: 1,
            setEnabledSensors: plain,
            enableSensorEvents: (m) => { w.sensorOn = m; },
            registerSensorDataListener: (m) => { w.beatsOn = m; },
            unregisterSensorDataListener: () => { w.beatsOn = null; },
        };
        G.Activity = { SPORT_RUNNING: 1, SUB_SPORT_GENERIC: 0, getActivityInfo: () => (w.recording ? { timerTime: w.recording.time ?? world.time - w.recording.from, elapsedDistance: w.recording.distance ?? null, currentSpeed: w.speed === null ? null : $.flt(w.speed) } : null) };
        G.ActivityRecording = { createSession: () => ({
            start() { w.recording = w.recording || { from: world.time }; w.recording.on = true; return true; },
            stop() { w.recording.on = false; return true; },
            isRecording: () => w.recording.on,
            save() { w.saved = true; w.recording = null; return true; },
            discard() { w.saved = false; w.recording = null; return true; },
        }) };
        G.Position = { LOCATION_CONTINUOUS: 1, LOCATION_DISABLE: 0, enableLocationEvents: plain };
        G.ActivityMonitor = { MOVE_BAR_LEVEL_MIN: 0, getInfo: () => ({ steps: w.steps, moveBarLevel: w.moveBar, activeMinutesWeek: { total: 95 }, activeMinutesWeekGoal: 150 }),
            // The watch saves a value about every two minutes
            getHeartRateHistory: (count, newestFirst) => {
                if (!newestFirst) throw new Error('order');
                const at = w.seconds() - (Math.floor(world.time / 1000) % 120);
                const list = w.history || [0, 1, 2].map((i) => ({ heartRate: w.hr === null ? 255 : w.hr, when: { value: () => at - 120 * i } }));
                return { next: () => (count-- > 0 && list.length ? list.shift() : null) };
            } };
        G.UserProfile = {
            HR_ZONE_SPORT_RUNNING: 1,
            getHeartRateZones: () => w.zones,
            getProfile: () => ({ ...w.profile, sleepTime: w.profile.sleepTime === null ? null : { value: () => w.profile.sleepTime }, wakeTime: w.profile.wakeTime === null ? null : { value: () => w.profile.wakeTime } }),
        };
        G.Time = { now: () => ({ value: () => w.seconds() }), Duration: class extends Base { initialize(s) { this.s = s; } } };
        G.Math = { sqrt: (x) => $.flt(Math.sqrt(x.v ?? x)), round: (x) => $.flt(Math.round(x.v)) };
        G.Background = {
            registerForTemporalEvent: (d) => { if (d.s < 300) throw new Error('too often'); w.background = d.s; w.eventAt = world.time + d.s * 1000; },
            deleteTemporalEvent: () => { w.background = null; },
            exit: () => { w.backgroundDone = true; },
        };
        G.Notifications = { showNotification: (title, text) => { w.notification = title; w.notifications.push(`${title} ${text}`); } };
        G.Communications = {
            HTTP_REQUEST_METHOD_POST: 3, REQUEST_CONTENT_TYPE_JSON: 1, HTTP_RESPONSE_CONTENT_TYPE_JSON: 0, BLE_CONNECTION_UNAVAILABLE: -104,
            cancelAllRequests: () => { world.jobs.filter((j) => j.watch === w).forEach((j) => { j.cancelled = true; }); },
            makeWebRequest: (url, body, options, done) => {
                const isLater = url.endsWith('/v1/later');
                if (isLater) world.later.push({ from: w, at: world.time, body: toJson(body), isOpen: w.isOpen });
                else w.requests++;
                const reply = (...a) => (options.opt('context') === null ? done.invoke(a[0], a[1]) : done.invoke(...a));
                const json = toJson(body);
                const context = options.opt('context');
                const job = { watch: w, at: world.time + world.requestMs, run: async () => {
                    if (!world.online || !world.relay) { reply(w.phone ? 404 : -104, null, context); return; }
                    if (job.cancelled) { reply(-1003, null, context); return; }
                    let [status, data] = await (isLater ? world.relay.later(world.time, json) : world.relay.sync(world.time, json));
                    const lie = isLater ? world.answerLater : world.answer;
                    if (lie) data = lie(w, data);
                    if (status === null) return;
                    reply(status, fromJson(data), context);
                } };
                world.jobs.push(job);
            },
        };
        G.StringUtil = { utf8ArrayToString: (a) => {
            try { return new TextDecoder('utf-8', { fatal: true }).decode(Buffer.from(a)); } catch (e) { throw new WatchError('utf8'); }
        },
        REPRESENTATION_BYTE_ARRAY: 1,
        REPRESENTATION_STRING_BASE64: 2,
        convertEncodedString: (data, o) => {
            const [from, to] = [o.opt('fromRepresentation'), o.opt('toRepresentation')];
            if (from === 1 && to === 2) return data.toBuffer().toString('base64');
            if (from !== 2 || to !== 1) throw new Error('representation');
            if (!/^[A-Za-z0-9+/]*={0,2}$/.test(data) || data.length % 4) throw new WatchError('base64');
            return Bytes.from(Buffer.from(data, 'base64'));
        } };
        G.Cryptography = this.crypto();
        G.Ant = this.radio();
        Object.assign(G, { WatchUi: this.ui() });
        G.Graphics = { COLOR_TRANSPARENT: -1, FONT_TINY: 'tiny', FONT_XTINY: 'xtiny', TEXT_JUSTIFY_CENTER: 1, TEXT_JUSTIFY_VCENTER: 4 };
        return G;
    }

    crypto() {
        const w = this;
        const randomBytes = (n) => new Bytes(Array.from({ length: n }, () => Math.floor(w.world.random() * 256)));
        class Hash extends Base {
            initialize() { this.h = crypto.createHash('sha256'); }
            update(b) { this.h.update(b.toBuffer()); }
            digest() { return Bytes.from(this.h.digest()); }
        }
        class Cipher extends Base {
            initialize(o) { this.key = o.opt('key').toBuffer();
                if (this.key.length !== 16) throw new Error('key size');
                this.cbc = o.opt('mode') === 2;
                this.iv = this.cbc ? o.opt('iv').toBuffer() : null;
                if (this.cbc && this.iv.length !== 16) throw new Error('iv size');
            }
            run(b, make) {
                if (this.cbc ? b.list.length % 16 : b.list.length !== 16) throw new Error('block size');
                const c = make(this.cbc ? 'aes-128-cbc' : 'aes-128-ecb', this.key, this.iv).setAutoPadding(false);
                return Bytes.from(Buffer.concat([c.update(b.toBuffer()), c.final()]));
            }
            encrypt(b) { return this.run(b, crypto.createCipheriv); }
            decrypt(b) { return this.run(b, crypto.createDecipheriv); }
        }
        class Hmac extends Base {
            initialize(o) { this.h = crypto.createHmac('sha256', o.opt('key').toBuffer()); }
            update(b) { this.h.update(b.toBuffer()); }
            digest() { return Bytes.from(this.h.digest()); }
        }
        class KeyPair extends Base {
            initialize() { this.ecdh = crypto.createECDH('prime256v1'); this.ecdh.generateKeys(); }
            getPublicKey() { return { getBytes: () => Bytes.from(this.ecdh.getPublicKey().subarray(1)) }; }
            getPrivateKey() { return this.ecdh; }
        }
        class KeyAgreement extends Base {
            initialize(o) { this.key = o.opt('privateKey'); }
            addKey(k) { this.other = k; }
            generateSecret() {
                try { return Bytes.from(this.key.computeSecret(Buffer.concat([Buffer.from([4]), this.other.toBuffer()]))); } catch (e) { throw new WatchError('key'); }
            }
        }
        return {
            HASH_SHA256: 1, CIPHER_AES128: 1, MODE_ECB: 1, MODE_CBC: 2, KEY_PAIR_ELLIPTIC_CURVE_SECP256R1: 1, KEY_AGREEMENT_ECDH: 1,
            Hash, Cipher, HashBasedMessageAuthenticationCode: Hmac, KeyPair, KeyAgreement, randomBytes, createPublicKey: (_, b) => b,
        };
    }

    radio() {
        const w = this;
        const world = this.world;
        class GenericChannel extends Base {
            initialize(method, assignment) {
                if (!w.ant || world.channels.filter((c) => c.watch === w).length >= w.maxChannels) throw new WatchError('no channel');
                Object.assign(this, { watch: w, notify: method, transmits: assignment.type === 1, opened: false, id: nextChannel++ });
                world.channels.push(this);
            }
            setDeviceConfig(c) { this.config = c; }
            open() {
                if (this.opened) throw new Error('opened twice');
                this.opened = true;
                this.synced = null;
                // Real channels start whenever they are opened: the phase within a period
                this.next = world.time + 10 + Math.floor(world.random() * 25) * 10;
                this.searchUntil = world.time + 30000;
            }
            close() { this.closeAt = world.time + 200; return true; }
            release() { world.channels = world.channels.filter((c) => c !== this); }
            sendBroadcast(m) { this.payload = m.getPayload(); }
            closed() { this.opened = false; this.closeAt = null; this.event([1, 7]); }
            event(payload) { this.notify.invoke(message(0x40, [...payload, 0, 0, 0, 0, 0, 0])); }
            step(time) {
                if (this.closeAt && time >= this.closeAt) { this.closed(); return; }
                if (!this.opened) return;
                if (!this.transmits) {
                    if (this.synced && time - this.heard > 2000) { this.synced = null; this.searchUntil = time + 30000; this.event([1, 8]); }
                    if (!this.synced && time >= this.searchUntil) this.closed();
                    return;
                }
                if (time < this.next) return;
                this.next += 250;
                if (!this.payload) return;
                world.air.push({ from: w, number: this.config.deviceNumber, type: this.config.deviceType, packet: this.payload.map((x) => x & 255) });
                for (const c of world.channels) {
                    const fits = c.watch !== w && !c.transmits && c.opened && world.near && world.canHear(c.watch, w) && c.config.deviceNumber === this.config.deviceNumber && c.config.deviceType === this.config.deviceType;
                    if (!fits || (c.synced && c.synced !== this)) continue;
                    // A watch that transmits at this instant hears nothing
                    const deaf = world.channels.some((x) => x.watch === c.watch && x.transmits && x.opened && (x.next === time || x.next - 250 === time));
                    if (deaf || world.random() < world.loss) continue;
                    c.synced = this;
                    c.heard = time;
                    c.notify.invoke(message(0x4E, this.payload));
                }
            }
        }
        const signed = (x) => (x << 24) >> 24;
        const message = (messageId, payload) => ({ messageId, getPayload: () => payload.map(signed) });
        class Message extends Base {
            initialize() {}
            setPayload(p) { if (p.length !== 8 || p.some((x) => x < 0 || x > 255)) throw new Error('payload'); this.p = p; }
            getPayload() { return this.p; }
        }
        class DeviceConfig extends Base {
            initialize(o) { for (const [k, v] of o.entries()) this[k.name] = v; if (this.deviceNumber < 0 || this.deviceNumber > 65535) throw new Error('number'); }
        }
        class ChannelAssignment extends Base { initialize(type) { this.type = type; } }
        return {
            GenericChannel, Message, DeviceConfig, ChannelAssignment,
            CHANNEL_TYPE_TX_NOT_RX: 1, CHANNEL_TYPE_RX_NOT_TX: 2, NETWORK_PUBLIC: 0,
            MSG_ID_BROADCAST_DATA: 0x4E, MSG_ID_CHANNEL_RESPONSE_EVENT: 0x40, MSG_ID_RF_EVENT: 1, MSG_CODE_EVENT_CHANNEL_CLOSED: 7,
        };
    }

    ui() {
        const w = this;
        const native = () => function () { w.pop(); return true; };
        class View extends Base { initialize() {} setActionMenuIndicator() {} }
        class BehaviorDelegate extends Base { initialize() {} }
        BehaviorDelegate.prototype.onBack = native();
        // The watch turns a tap or the start button into onSelect where the app has no onTap or onKey
        BehaviorDelegate.prototype.onTap = function () { return this.onSelect ? this.onSelect() : false; };
        class Menu2InputDelegate extends Base { initialize() {} }
        Menu2InputDelegate.prototype.onBack = native();
        class CustomMenu extends Base {
            initialize(itemHeight, _, options) { Object.assign(this, { items: [], itemHeight, titleHeight: options.opt('titleItemHeight'), focus: 0 }); }
            updateItem(i, at) { if (this.items[at] !== i) throw new Error('wrong row'); w.updatedRows = (w.updatedRows || 0) + 1; w.dirty = true; }
            addItem(i) { i.menu = this; this.items.push(i); }
            //! How the watch probably lays the menu out. Only for the preview.
            render(dc) {
                const first = (w.width - this.itemHeight) / 2 - this.focus * this.itemHeight;
                this.drawTitle(dc.part(first - this.titleHeight, this.titleHeight));
                this.items.forEach((item, i) => {
                    const y = first + i * this.itemHeight;
                    if (y < w.width) item.draw(dc.part(y, this.itemHeight));
                });
            }
        }
        class CustomMenuItem extends Base {
            initialize(id) { this.id = id; }
            getId() { return this.id; }
            isFocused() { return this.menu.items.indexOf(this) === this.menu.focus; }
        }
        class TextPicker extends Base { initialize(text) { this.text = text; } }
        return {
            View, BehaviorDelegate, Menu2InputDelegate, CustomMenu, CustomMenuItem, TextPicker, TextPickerDelegate: class extends Base { initialize() {} },
            pushView: (v, d) => w.push(v, d), switchToView: (v, d) => w.switchTo(v, d), popView: () => w.pop(), requestUpdate: () => { w.dirty = true; },
            loadResource: (id) => w.string(id), KEY_ENTER: 4,
            SLIDE_LEFT: 1, SLIDE_RIGHT: 2, SLIDE_UP: 3, SLIDE_DOWN: 4, SLIDE_IMMEDIATE: 0,
        };
    }
}

const resources = {};
let texts = null;
function strings() {
    if (!texts) {
        const xml = require('fs').readFileSync(path.join(__dirname, '../watch/resources/strings/strings.xml'), 'utf8');
        texts = Object.fromEntries([...xml.matchAll(/<string id="(\w+)">([^<]*)</g)].map((m) => [m[1], m[2]]));
    }
    return texts;
}

//! Records what is drawn. Garmin's font is guessed: 8 % of the screen high, half as wide on average.
class Dc extends Base {
    constructor(watch, out, top = 0, height = watch.width) { super(); Object.assign(this, { watch, out, top, height }); }
    part(top, height) { return new Dc(this.watch, this.out, top, height); }
    getWidth() { return this.watch.width; }
    getHeight() { return this.height; }
    setColor(color) { this.color = color; }
    clear() { this.out.push(['rect', 0, this.top, this.watch.width, this.height, 0]); }
    fillRectangle(x, y, width, height) {
        for (const v of [x, y, width, height]) if (typeof v !== 'number') throw new Error('not a whole pixel');
        if (width < 0 || height < 0) throw new Error('negative size');
        this.out.push(['rect', x, y + this.top, width, height, this.color]);
    }
    getFontHeight(font) { return Math.round(this.watch.width * (font === 'tiny' ? 0.1 : 0.08)); }
    getTextWidthInPixels(text, font) { return Math.round([...text].length * this.getFontHeight(font) * 0.42); }
    drawText(x, y, font, text, justify) { this.out.push(['text', x, y + this.top, this.getFontHeight(font), text, this.color, justify & 4 ? 1 : 0]); }
}

function seeded(seed) {
    return () => { seed = (seed + 0x6D2B79F5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}

module.exports = { World, Watch, Relay, seeded, $ };
