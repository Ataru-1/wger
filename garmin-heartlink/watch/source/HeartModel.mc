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

//! The short animation around the heart
module Effect {
    const NONE = 0;
    const SENDING = 1;
    const RECEIVING = 2;
}

//! Everything the app knows and does. The view only draws it, the delegates only call it.
class HeartModel {
    private const TICK_MS = 50; // the shortest interval Connect IQ timers allow
    private const PLAY_MS = 12000;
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
    var friendBeat as BeatEngine;

    private var _timer as Timer.Timer;
    private var _feel as Number = Feel.MINE;
    private var _feelRun as Number = Feel.OFF;

    private var _playing as Boolean = false;
    private var _playAt as Number = 0;
    private var _playHr as Number = 0;

    private var _notice as ResourceId? = null;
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
    private var _effect as Number = Effect.NONE;
    private var _effectAt as Number = 0;
    private var _pairedAt as Number? = null;

    //! Set while the friend's and my watch are being paired
    var pairing as Pairing? = null;
    //! Set by a screen that has moving parts
    var isAnimated as Boolean = false;
    //! The breathing screen is open: it has its own vibration
    var isBreathing as Boolean = false;
    //! Alert that no screen has shown yet
    var alert as Number = Alert.NONE;

    function initialize() {
        sensor = new PulseSensor();
        link = new Link();
        run = new RunSession();
        myBeat = new BeatEngine();
        friendBeat = new BeatEngine();
        _timer = new Timer.Timer();
        _guard = new HeartGuard();
        var now = System.getTimer();
        _checkedAt = now;
        _movedAt = now;
        _mutedUntil = now;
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
        run.finishOnExit();
    }

    //! The only timer in the app
    function onTick() as Void {
        var now = System.getTimer();
        var myHr = sensor.getRate();
        link.tick(now, myHr, run.isActive());
        tickPairing(now);
        if (now - _checkedAt >= 1000) {
            _checkedAt = now;
            checkHeart(now, myHr);
        }

        var pulse = link.takePulse();
        if (pulse != null) {
            play(pulse, now);
        }
        if (_playing && now - _playAt > PLAY_MS) {
            _playing = false;
            friendBeat.reset();
        }
        var notice = link.takeNotice();
        if (notice != null) {
            showNotice(notice);
        }

        var myFrame = myBeat.frame;
        var friendFrame = friendBeat.frame;
        myBeat.push(sensor.takeNew(), 4);
        var myStart = myBeat.tick(now, myHr);
        var friendStart = friendBeat.tick(now, getFriendRate());

        var feel = isBreathing || now - _mutedUntil < 0 ? Feel.OFF : getFeel();
        if (myStart && feel == Feel.MINE) {
            myBeat.vibrate();
        } else if (friendStart && feel == Feel.FRIEND) {
            friendBeat.vibrate();
        }

        // Redraw when a heart changes size and once a second for the texts, and ten times a
        // second only while something moves
        var wait = isAnimated || getEffect() != Effect.NONE ? 100 : 1000;
        if (myFrame != myBeat.frame || friendFrame != friendBeat.frame || now - _drawnAt >= wait) {
            _drawnAt = now;
            WatchUi.requestUpdate();
        }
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
            mute(now, 600);
            Buzz.hint();
            showNoticeFor(Rez.Strings.GoodPace, 6000);
        } else if (kind == Alert.HELP || (kind != Alert.NONE && !isBreathing)) {
            alert = kind;
            mute(now, ALERT_MUTE_MS);
            Buzz.alert();
            lightUp();
        }
        if (alert != Alert.NONE && pairing == null) {
            AlertView.show(self, alert);
            alert = Alert.NONE;
        }

        AlertView.expire(now);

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
        if (run.isActive() || isBreathing || pairing != null
            || (nudgedAt != null && now - nudgedAt < NUDGE_EVERY_MS)
            || Settings.getNumber(Settings.MOVE, Settings.MOVE_OPEN) == Settings.OFF
            || !MoveReminder.isDue()) {
            return;
        }
        _nudgedAt = now;
        mute(now, 600);
        Buzz.hint();
        showNoticeFor(Rez.Strings.TimeToMove, 10000);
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
        link.pause();
        _pairedAt = null;
        var started = new Pairing(shows, System.getTimer());
        pairing = started;
        return started;
    }

    //! The pairing screen was closed
    function leavePairing() as Void {
        if (_pairedAt == null && pairing != null) {
            cancelPairing();
            link.reload();
        }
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
            Friends.add(secret);
            Buzz.hint();
        } else if (pairedAt != null && now - pairedAt > PAIRED_MS) {
            // Until now we have told the other watch that all is well
            cancelPairing();
            link.reload();
        }
    }

    //! Share with somebody else from the list
    function useFriend(id as String) as Void {
        Friends.activate(id);
        link.reload();
        WatchUi.requestUpdate();
    }

    function removeFriend(id as String) as Void {
        Friends.remove(id);
        link.reload();
    }

    private function startEffect(effect as Number) as Void {
        _effect = effect;
        _effectAt = System.getTimer();
    }

    function getEffect() as Number {
        if (_effect != Effect.NONE && System.getTimer() - _effectAt >= EFFECT_MS) {
            _effect = Effect.NONE;
        }
        return _effect;
    }

    //! Step 0 to 5 of the running animation
    function getEffectStep() as Number {
        return (System.getTimer() - _effectAt) * 6 / EFFECT_MS;
    }

    private function play(pulse as Dictionary, now as Number) as Void {
        _playHr = Link.validRate(pulse["hr"]) as Number;
        _playing = true;
        _playAt = now;
        friendBeat.reset();
        // Replay the friend's real rhythm where we have it; the rate fills the rest
        var beats = pulse["beats"];
        var valid = [] as Array<Number>;
        if (beats instanceof Array) {
            for (var i = 0; i < beats.size(); i++) {
                var ms = beats[i];
                if (ms instanceof Number && ms >= 240 && ms <= 2400) {
                    valid.add(ms);
                }
            }
        }
        friendBeat.push(valid, 12);
        startEffect(Effect.RECEIVING);
        lightUp();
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

    //! A pulse the friend sent is being played right now
    function isPlaying() as Boolean {
        return _playing;
    }

    //! The rate the friend's heart is drawn and felt with, or null
    function getFriendRate() as Number? {
        return _playing ? _playHr : link.getFriendRate();
    }

    //! Which heart vibrates now. A pulse sent by the friend is always felt.
    function getFeel() as Number {
        if (_playing) {
            return Feel.FRIEND;
        }
        return getFeelChoice();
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
        }
        WatchUi.requestUpdate();
    }

    function sendPulse() as Void {
        var hr = sensor.getRate();
        if (hr == null) {
            showNotice(Rez.Strings.NoOwnPulse);
        } else if (link.sendTap(hr, sensor.getRecent())) {
            startEffect(Effect.SENDING);
        }
    }

    function startRun() as Void {
        if (run.start()) {
            _feelRun = Feel.OFF;
        } else {
            showNotice(Rez.Strings.RunFailed);
        }
        WatchUi.requestUpdate();
    }

    function showNotice(text as ResourceId) as Void {
        showNoticeFor(text, NOTICE_MS);
    }

    private function showNoticeFor(text as ResourceId, ms as Number) as Void {
        _noticeMs = ms;
        _notice = text;
        _noticeAt = System.getTimer();
        WatchUi.requestUpdate();
    }

    //! Short message for the bottom of the screen
    function getStatusText() as ResourceId {
        var notice = _notice;
        if (notice != null && System.getTimer() - _noticeAt < _noticeMs) {
            return notice;
        }
        _notice = null;
        switch (link.getStatus()) {
            case LinkStatus.NO_FRIENDS: return Rez.Strings.AddAFriend;
            case LinkStatus.PICK_FRIEND: return Rez.Strings.PickFriend;
            case LinkStatus.NO_PHONE: return Rez.Strings.NoPhone;
            case LinkStatus.NO_SERVER: return Rez.Strings.NoServer;
            case LinkStatus.BAD_CODE: return Rez.Strings.BadCode;
            case LinkStatus.ROOM_FULL: return Rez.Strings.RoomFull;
            case LinkStatus.CONNECTING: return Rez.Strings.Connecting;
            case LinkStatus.NO_RADIO: return Rez.Strings.NoRadio;
        }
        if (!link.hasFriend) {
            return Rez.Strings.NoFriend;
        }
        if (link.isFriendStale()) {
            return Rez.Strings.FriendLost;
        }
        if (link.getFriendRate() == null) {
            return Rez.Strings.FriendNoPulse;
        }
        return Rez.Strings.TapToSend;
    }
}
