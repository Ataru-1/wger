import Toybox.ActivityMonitor;
import Toybox.Attention;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

//! Which heart the user wants to feel
module Feel {
    const MINE = 0;
    const FRIEND = 1;
    const OFF = 2;
}

//! What the main screen shows outside of a run
module Page {
    const ONE = 0;  // one big heart
    const BOTH = 1; // mine and the friend's
}

//! Everything the app knows and does. The view only draws it, the delegates only call it.
class HeartModel {
    private const TICK_MS = 50; // the shortest interval Connect IQ timers allow
    private const PLAY_MS = 12000;
    private const PLAY_SHORT_MS = 6000; // in a run, or when the next friend is waiting
    private const MESSAGE_MS = 6000;
    private const REPLIED_MS = 2500;
    private const TOUCH_GUARD_MS = 700; // a finger that was already on its way is no reply
    private const ATTENTION_MS = 700;
    private const REPLAY_MS = 3000;
    private const NOTICE_MS = 3000;
    private const EFFECT_MS = 1200;
    private const ALERT_MUTE_MS = 2500;
    private const NUDGE_EVERY_MS = 3600000;
    private const LOG_EVERY_MS = 3600000;
    private const PAIRED_MS = 8000;

    var sensor as PulseSensor;
    var link as Link;
    var run as RunSession;
    var myBeat as BeatEngine;
    var friendBeat as BeatEngine; // of the friend on the screen
    var pulseBeat as BeatEngine;  // of a pulse that a friend has sent

    private var _timer as Timer.Timer;
    private var _feel as Number = Feel.MINE;
    private var _feelRun as Number = Feel.OFF;

    private var _page as Number;

    //! The pulse a friend sent, while it is felt
    var playing as Pulse? = null;
    private var _playAt as Number = 0;
    private var _waiting as Array<Pulse> = [] as Array<Pulse>; // one per friend at most
    //! The pulse the message box is about, while it is open
    var message as Pulse? = null;
    private var _messageAt as Number = 0;
    private var _messageMs as Number = 0;
    //! What became of my reply, null = none yet
    var replyText as String? = null;

    private var _notice as String? = null;
    private var _noticeAt as Number = 0;
    private var _noticeMs as Number = 0;
    private var _drawnAt as Number = 0;

    private var _guard as HeartGuard;
    private var _autoRunLimit as Number = 0;
    private var _checkedAt as Number;
    private var _movedAt as Number;
    private var _steps as Number? = null;
    private var _nudgedAt as Number? = null;
    private var _loggedAt as Number? = null;
    private var _mutedUntil as Number;
    private var _alertUntil as Number; // the end of the last warning
    private var _buzzUntil as Number; // the end of the last short vibration
    private var _sentAt as Number? = null;
    private var _pairedAt as Number? = null;
    private var _record as RunRecord? = null; // of the run that is going on

    //! Set while the friend's and my watch are being paired
    var pairing as Pairing? = null;
    //! Set by a screen that has moving parts
    var isAnimated as Boolean = false;
    //! The breathing screen is open: it has its own vibration
    var isBreathing as Boolean = false;
    //! The friend list, while it is open: its rows show live pulses
    var friendMenu as PixelMenu? = null;
    //! The heart screen is on top
    var isMainVisible as Boolean = false;
    //! Garmin's keyboard is open. Nothing may cover it, or the typed text could get lost.
    var isTyping as Boolean = false;
    //! Alert that no screen has shown yet
    var alert as Number = Alert.NONE;

    function initialize() {
        sensor = new PulseSensor();
        link = new Link();
        run = new RunSession();
        myBeat = new BeatEngine();
        friendBeat = new BeatEngine();
        pulseBeat = new BeatEngine();
        var feel = Settings.getNumber(Settings.HEARTBEAT, Feel.MINE);
        _feel = feel == Feel.FRIEND || feel == Feel.OFF ? feel : Feel.MINE;
        Buzz.load();
        _page = Settings.getNumber(Settings.PAGE, Page.ONE);
        _timer = new Timer.Timer();
        _guard = new HeartGuard();
        RunLog.forgetStrangers(); // the shared code may be a new one
        var now = System.getTimer();
        _checkedAt = now;
        _movedAt = now;
        _mutedUntil = now;
        _alertUntil = now;
        _buzzUntil = now;
    }

    function start() as Void {
        sensor.start();
        _autoRunLimit = HeartGuard.autoRunLimit();
        _timer.start(method(:onTick), TICK_MS, true);
    }

    function stop() as Void {
        _timer.stop();
        sensor.stop();
        cancelPairing();
        link.stop();
        // A run is still open: keep it unless it is too short to matter
        finishRun(run.getTimerMs() >= 60000);
    }

    //! The only timer in the app
    function onTick() as Void {
        var now = System.getTimer();
        var myHr = sensor.getRate();
        link.tick(now, myHr, run.getPace());
        tickPairing(now);
        if (now - _checkedAt >= 1000) {
            _checkedAt = now;
            run.tick();
            record(now, myHr);
            checkHeart(now, myHr);
        }

        tickPulses(now);
        var notice = link.takeNotice();
        if (notice != null) {
            showNotice(notice);
            if (replyText != null) {
                replyText = notice;
            }
        }

        var frames = myBeat.frame + 3 * friendBeat.frame + 9 * pulseBeat.frame;
        myBeat.push(sensor.takeNew(), 4);
        var pulse = playing;
        var myStart = myBeat.tick(now, myHr);
        var friendStart = friendBeat.tick(now, getViewedRate());
        var pulseStart = pulseBeat.tick(now, pulse != null ? pulse.hr : null);

        // Never two rhythms at once
        if (now - _mutedUntil >= 0) {
            if (pulse != null) {
                beat(pulseStart, pulseBeat, now);
            } else if (!isBreathing && getFeelChoice() == Feel.MINE) {
                beat(myStart, myBeat, now);
            } else if (!isBreathing && getFeelChoice() == Feel.FRIEND) {
                beat(friendStart, friendBeat, now);
            }
        }

        // Redraw when a heart changes size and once a second for the texts, and ten times a
        // second only while something moves
        var wait = isAnimated || isSending() ? 100 : 1000;
        if (frames != myBeat.frame + 3 * friendBeat.frame + 9 * pulseBeat.frame || now - _drawnAt >= wait) {
            _drawnAt = now;
            WatchUi.requestUpdate();
        }
    }

    //! For the run log, once a second
    private function record(now as Number, myHr as Number?) as Void {
        var running = _record;
        if (running == null) {
            return;
        }
        if (run.isActive() && !run.isPaused()) {
            running.tick(now, myHr, link.friends);
        } else {
            running.pause();
        }
    }

    private function beat(isStart as Boolean, engine as BeatEngine, now as Number) as Void {
        if (isStart && now - _buzzUntil >= 0) {
            _buzzUntil = now + engine.vibrate();
        }
    }

    //! One short vibration, unless a friend's pulse or an alert needs the motor
    private function hint(now as Number) as Void {
        if (playing == null && now - _mutedUntil >= 0) {
            mute(now, 600);
            Buzz.hint();
        }
    }

    //! The breathing screen asks here before it vibrates
    function breatheCue(isIn as Boolean) as Void {
        var now = System.getTimer();
        if (playing != null || now - _mutedUntil < 0) {
            return;
        }
        _buzzUntil = now + 300;
        if (isIn) {
            Buzz.breatheIn();
        } else {
            Buzz.breatheOut();
        }
    }

    // --- Pulses from friends ---

    private function tickPulses(now as Number) as Void {
        for (var pulse = link.takePulse(); pulse != null; pulse = link.takePulse()) {
            receive(pulse, now);
        }
        var current = playing;
        if (current != null) {
            var isShort = run.isActive() || _waiting.size() > 0;
            if (link.find(current.from.friend.id) == null || now - _playAt > (isShort ? PLAY_SHORT_MS : PLAY_MS)) {
                playing = null;
                pulseBeat.reset();
                if (current == message && replyText == null) {
                    closeMessage();
                }
            }
        }
        if (message != null && now - _messageAt > _messageMs) {
            closeMessage();
        }
        if (playing == null && message == null && _waiting.size() > 0 && alert == Alert.NONE && !AlertView.isOpen()
            && !isTyping && now - _mutedUntil >= 0 && now - _buzzUntil >= 0) {
            var next = _waiting[0];
            _waiting = _waiting.slice(1, null) as Array<Pulse>;
            if (link.find(next.from.friend.id) != null) {
                announce(next, now);
            }
        }
    }

    //! Of each friend only the newest pulse waits, so they cannot pile up
    private function receive(pulse as Pulse, now as Number) as Void {
        var current = playing;
        if (current != null && current.from == pulse.from) {
            play(pulse, now); // starts over, without another message
            if (message == current) {
                message = pulse;
            }
            return;
        }
        for (var i = 0; i < _waiting.size(); i++) {
            if (_waiting[i].from == pulse.from) {
                _waiting[i] = pulse;
                return;
            }
        }
        _waiting.add(pulse);
    }

    //! Buzz, message box and the friend's heartbeat
    private function announce(pulse as Pulse, now as Number) as Void {
        mute(now, ATTENTION_MS);
        Buzz.message();
        play(pulse, now);
        lightUp();
        message = pulse;
        replyText = null;
        _messageAt = now;
        _messageMs = MESSAGE_MS;
        if (run.isActive() && isMainVisible) {
            WatchUi.requestUpdate(); // the run screen shows it between its numbers
            return;
        }
        if (isMainVisible && viewed() != pulse.from) {
            _messageMs = PLAY_MS; // the screen behind shows somebody else
        }
        MessageView.open(self);
    }

    private function play(pulse as Pulse, now as Number) as Void {
        playing = pulse;
        _playAt = now;
        pulseBeat.reset();
        // Replay the friend's real rhythm where we have it; the rate fills the rest
        pulseBeat.push(pulse.beats, 12);
    }

    //! An alert goes first. A pulse that has hardly begun comes again afterwards.
    private function interruptPulse(now as Number) as Void {
        var current = playing;
        playing = null;
        message = null;
        replyText = null;
        pulseBeat.reset();
        if (current != null && now - _playAt < REPLAY_MS) {
            var rest = _waiting;
            _waiting = [current] as Array<Pulse>;
            for (var i = 0; i < rest.size(); i++) {
                if (rest[i].from != current.from) {
                    _waiting.add(rest[i]);
                }
            }
        }
    }

    function closeMessage() as Void {
        message = null;
        replyText = null;
        MessageView.close();
        WatchUi.requestUpdate();
    }

    //! Tap on the message: send my pulse to the friend it is from, whoever I am viewing
    function reply() as Void {
        var pulse = message;
        var now = System.getTimer();
        if (pulse == null || replyText != null || now - _messageAt < TOUCH_GUARD_MS) {
            return;
        }
        replyText = Texts.sendingTo(pulse.from.friend.name);
        var problem = sendTo(pulse.from);
        if (problem != null) {
            replyText = problem;
        }
        _messageAt = now;
        _messageMs = REPLIED_MS;
        WatchUi.requestUpdate();
    }

    //! Once a second: high heart rate, sitting for long, the daily resting heart rate
    private function checkHeart(now as Number, hr as Number?) as Void {
        var steps = ActivityMonitor.getInfo().steps;
        var before = _steps;
        if (steps != null) {
            if (before != null && steps != before) {
                _movedAt = now;
            }
            _steps = steps;
        }

        var kind = _guard.tick(now, hr, run.isActive(), getLimit(run.isActive()), _movedAt);
        if (kind == Alert.GOOD_PACE) {
            hint(now);
            showNoticeFor(Texts.get(Rez.Strings.GoodPace), 6000);
        } else if (kind == Alert.HELP || (kind != Alert.NONE && !isBreathing)) {
            alert = kind;
            mute(now, ALERT_MUTE_MS);
            _alertUntil = now + ALERT_MUTE_MS;
            Buzz.alert();
            lightUp();
        }
        if (alert != Alert.NONE && pairing == null) {
            interruptPulse(now);
            AlertView.show(self, alert);
            alert = Alert.NONE;
        }

        AlertView.expire(now);
        var menu = friendMenu;
        if (menu != null && message == null) {
            menu.refreshRates();
        }

        nudge(now);
        var loggedAt = _loggedAt;
        if (loggedAt == null || now - loggedAt >= LOG_EVERY_MS) {
            _loggedAt = now;
            HeartLog.record();
        }
    }

    //! Beats per minute above which we warn, 0 = never
    function getLimit(running as Boolean) as Number {
        if (!running) {
            return Settings.getNumber(Settings.REST_LIMIT, Settings.DEFAULT_REST_LIMIT);
        }
        var limit = Settings.getNumber(Settings.RUN_LIMIT, Settings.AUTO);
        return limit == Settings.AUTO ? _autoRunLimit : limit;
    }

    function getAutoRunLimit() as Number {
        return _autoRunLimit;
    }

    private function nudge(now as Number) as Void {
        var nudgedAt = _nudgedAt;
        if (run.isActive() || isBreathing || pairing != null || playing != null
            || (nudgedAt != null && now - nudgedAt < NUDGE_EVERY_MS)
            || Settings.getNumber(Settings.MOVE, Settings.MOVE_OPEN) == Settings.OFF
            || !MoveReminder.isDue()) {
            return;
        }
        _nudgedAt = now;
        hint(now);
        showNoticeFor(Texts.get(Rez.Strings.TimeToMove), 10000);
    }

    //! No heartbeat vibration for a while, so that two vibrations never mix
    private function mute(now as Number, ms as Number) as Void {
        if (now + ms - _mutedUntil > 0) {
            _mutedUntil = now + ms;
        }
    }

    //! Pair with a new friend. The radio is used for this alone in the meantime.
    function startPairing(shows as Boolean) as Pairing {
        cancelPairing();
        link.setRadio(false);
        _pairedAt = null;
        var started = new Pairing(shows, Friends.myNumber(), System.getTimer());
        pairing = started;
        return started;
    }

    //! The pairing screen was closed
    function leavePairing() as Void {
        if (_pairedAt == null && pairing != null) {
            endPairing();
        }
    }

    private function endPairing() as Void {
        cancelPairing();
        link.setRadio(true);
        link.refresh();
    }

    private function cancelPairing() as Void {
        var current = pairing;
        pairing = null;
        if (current != null) {
            current.radio.stop();
        }
    }

    private function tickPairing(now as Number) as Void {
        var current = pairing;
        if (current == null) {
            return;
        }
        current.tick(now);
        var pairedAt = _pairedAt;
        var secret = current.exchange.getSecret();
        if (pairedAt == null && secret != null) {
            _pairedAt = now;
            Friends.add(secret, current.exchange.friendNumber);
            hint(now);
        } else if (pairedAt != null && now - pairedAt > PAIRED_MS) {
            // Until now we have told the other watch that all is well
            endPairing();
        }
    }

    //! Look at somebody else's heart. Who gets my pulse does not change.
    function viewFriend(id as String) as Void {
        Friends.view(id);
        friendBeat.reset();
        link.refresh();
        WatchUi.requestUpdate();
    }

    //! Stop or go on sharing my pulse with one friend
    function setPaused(id as String, isPaused as Boolean) as Void {
        var found = link.find(id);
        if (found != null) {
            found.friend.isPaused = isPaused;
            Friends.update(found.friend);
            link.refresh();
        }
    }

    function removeFriend(id as String) as Void {
        Friends.remove(id);
        RunLog.forgetStrangers();
        link.refresh();
    }

    function viewed() as FriendLink? {
        return link.viewed;
    }

    function getViewedName() as String {
        var current = link.viewed;
        return Texts.nameOr(current != null ? current.friend.name : "");
    }

    //! My pixels are flying to the friend
    function isSending() as Boolean {
        var at = _sentAt;
        return at != null && System.getTimer() - at < EFFECT_MS;
    }

    //! Step 0 to 5 of that
    function getSendingStep() as Number {
        var at = _sentAt;
        return at == null ? 0 : (System.getTimer() - at) * 6 / EFFECT_MS;
    }

    private function lightUp() as Void {
        if (Attention has :backlight) {
            try {
                Attention.backlight(true);
            } catch (e) {
                // Burn-in protection may refuse this. The vibration still plays.
            }
        }
    }

    //! The friend on the screen has sent a pulse, and it is being played
    function isViewedPlaying() as Boolean {
        var pulse = playing;
        return pulse != null && pulse.from == link.viewed;
    }

    private function getViewedRate() as Number? {
        var current = link.viewed;
        return current != null ? current.getRate() : null;
    }

    //! The rate to show for the friend on the screen, or null
    function getFriendRate() as Number? {
        var pulse = playing;
        return pulse != null && pulse.from == link.viewed ? pulse.hr : getViewedRate();
    }

    //! Seconds for a kilometer of the friend on the screen, or null: not running, or no news
    function getFriendPace() as Number? {
        var current = link.viewed;
        return current != null ? current.getPace() : null;
    }

    //! Pulse of the friend on the screen from while the app is closed there, null if there is none
    //! or a live one. Never shown without its age.
    function getClosedRate() as Number? {
        var current = link.viewed;
        return current != null && getFriendRate() == null && current.getClosedAge() != null ? current.closed.rate : null;
    }

    //! Share also when the app is closed, or not
    function setClosed(isOn as Boolean) as Void {
        Settings.set(Closed.SETTING, isOn ? 1 : 0);
        link.refresh();
    }

    //! Colors of that friend's heart
    function getFriendColors() as Array<Number> {
        var current = link.viewed;
        return Palette.FRIENDS[current != null ? current.friend.color : 0];
    }

    //! Size of that friend's heart
    function getFriendFrame() as Number {
        return isViewedPlaying() ? pulseBeat.frame : friendBeat.frame;
    }

    function getPage() as Number {
        return _page;
    }

    function turnPage() as Void {
        _page = _page == Page.ONE ? Page.BOTH : Page.ONE;
        Settings.set(Settings.PAGE, _page);
        WatchUi.requestUpdate();
    }

    //! What the user has picked. Running has its own choice, which starts as off.
    function getFeelChoice() as Number {
        return run.isActive() ? _feelRun : _feel;
    }

    function setFeel(feel as Number) as Void {
        if (run.isActive()) {
            _feelRun = feel;
        } else {
            _feel = feel;
            Settings.set(Settings.HEARTBEAT, feel);
        }
        WatchUi.requestUpdate();
    }

    //! Vibrate at all. A warning that is sounding goes on.
    function setBuzzing(isOn as Boolean) as Void {
        Settings.set(Settings.BUZZING, isOn ? 1 : Settings.OFF);
        Buzz.isOn = isOn;
        var now = System.getTimer();
        if (now - _alertUntil >= 0) {
            if (isOn) {
                mute(now, 600);
                Buzz.hint(); // so this is how it feels
            } else {
                Buzz.stop();
            }
        }
        WatchUi.requestUpdate();
    }

    //! To the friend on the screen
    function sendPulse() as Void {
        var target = link.viewed;
        if (target == null) {
            return;
        }
        var problem = sendTo(target);
        if (problem != null) {
            showNotice(problem);
        }
    }

    //! Returns why it is not possible, or null
    private function sendTo(target as FriendLink) as String? {
        var hr = sensor.getRate();
        if (target.friend.isPaused) {
            return Texts.get(Rez.Strings.SharingPaused);
        }
        if (hr == null) {
            return Texts.get(Rez.Strings.NoOwnPulse);
        }
        if (!link.sendTap(target, hr, sensor.getRecent())) {
            // Not getStatusText(): that may still be saying something else
            return Texts.get(target == link.viewed ? getStatusId() : Rez.Strings.NotSent);
        }
        _sentAt = System.getTimer();
        return target.isTapWaiting() ? null : Texts.get(Rez.Strings.TapWaits);
    }

    function startRun() as Void {
        if (run.start()) {
            _feelRun = Feel.OFF;
            _record = new RunRecord();
        } else {
            showNotice(Texts.get(Rez.Strings.RunFailed));
        }
        WatchUi.requestUpdate();
    }

    //! The log gets only what the watch has really saved
    function finishRun(save as Boolean) as Void {
        var running = _record;
        _record = null;
        if (!run.isActive()) {
            return;
        }
        // The watch forgets time and distance when it saves
        var entry = running != null ? running.finish(run.getTimerMs(), run.getDistance()) : null;
        var isSaved = run.finish(save);
        if (isSaved && entry != null) {
            RunLog.add(entry);
            RunLog.forgetStrangers(); // somebody removed during the run
        }
        if (save) {
            showNotice(Texts.get(isSaved ? Rez.Strings.RunSaved : Rez.Strings.RunNotSaved));
        }
    }

    function showNotice(text as String) as Void {
        showNoticeFor(text, NOTICE_MS);
    }

    private function showNoticeFor(text as String, ms as Number) as Void {
        _noticeMs = ms;
        _notice = text;
        _noticeAt = System.getTimer();
        WatchUi.requestUpdate();
    }

    //! Short message for the bottom of the screen
    function getStatusText() as String {
        var notice = _notice;
        if (notice != null && System.getTimer() - _noticeAt < _noticeMs) {
            return notice;
        }
        _notice = null;
        var current = link.viewed;
        if (current != null && getClosedRate() != null) {
            var age = Texts.minutesAgo(current.getClosedAge() as Number);
            return Pixel.shorten(getViewedName(), run.isActive() ? 4 : 8) + (run.isActive() ? " " + current.closed.rate.toString() : "") + " " + age;
        }
        return Texts.get(getStatusId());
    }

    private function getStatusId() as ResourceId {
        switch (link.getStatus()) {
            case LinkStatus.NO_FRIENDS: return Rez.Strings.AddAFriend;
            case LinkStatus.NO_PHONE: return Rez.Strings.NoPhone;
            case LinkStatus.NO_SERVER: return Rez.Strings.NoServer;
            case LinkStatus.BAD_CODE: return Rez.Strings.BadCode;
            case LinkStatus.ROOM_FULL: return Rez.Strings.RoomFull;
            case LinkStatus.CONNECTING: return Rez.Strings.Connecting;
            case LinkStatus.NO_RADIO: return Rez.Strings.NoRadio;
        }
        var current = link.viewed;
        if (current == null || !current.isKnown) {
            return Rez.Strings.NoFriend;
        }
        if (current.isStale(System.getTimer())) {
            return Rez.Strings.FriendLost;
        }
        if (current.getRate() == null) {
            return Rez.Strings.FriendNoPulse;
        }
        return current.friend.isPaused ? Rez.Strings.SharingPaused : Rez.Strings.TapToSend;
    }
}
