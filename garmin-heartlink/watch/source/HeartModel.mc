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

//! Everything the app knows and does. The view only draws it, the delegates only call it.
class HeartModel {
    private const TICK_MS = 50; // the shortest interval Connect IQ timers allow
    private const PLAY_MS = 12000;
    private const NOTICE_MS = 3000;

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
    private var _drawnAt as Number = 0;

    function initialize() {
        sensor = new PulseSensor();
        link = new Link();
        run = new RunSession();
        myBeat = new BeatEngine();
        friendBeat = new BeatEngine();
        _timer = new Timer.Timer();
    }

    function start() as Void {
        sensor.start();
        _timer.start(method(:onTick), TICK_MS, true);
    }

    function stop() as Void {
        _timer.stop();
        sensor.stop();
        link.stop();
        run.finishOnExit();
    }

    //! The only timer in the app
    function onTick() as Void {
        var now = System.getTimer();
        var myHr = sensor.getRate();
        link.tick(now, myHr, run.isActive());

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

        var feel = getFeel();
        if (myStart && feel == Feel.MINE) {
            myBeat.vibrate();
        } else if (friendStart && feel == Feel.FRIEND) {
            friendBeat.vibrate();
        }

        // Redraw only when a heart changes size, and once a second for the texts
        if (myFrame != myBeat.frame || friendFrame != friendBeat.frame || now - _drawnAt >= 1000) {
            _drawnAt = now;
            WatchUi.requestUpdate();
        }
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
        } else {
            link.sendTap(hr, sensor.getRecent());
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
        _notice = text;
        _noticeAt = System.getTimer();
        WatchUi.requestUpdate();
    }

    //! Short message for the bottom of the screen
    function getStatusText() as ResourceId {
        var notice = _notice;
        if (notice != null && System.getTimer() - _noticeAt < NOTICE_MS) {
            return notice;
        }
        _notice = null;
        switch (link.status) {
            case LinkStatus.NOT_SET_UP: return Rez.Strings.Setup;
            case LinkStatus.NO_PHONE: return Rez.Strings.NoPhone;
            case LinkStatus.NO_SERVER: return Rez.Strings.NoServer;
            case LinkStatus.BAD_CODE: return Rez.Strings.BadCode;
            case LinkStatus.ROOM_FULL: return Rez.Strings.RoomFull;
            case LinkStatus.CONNECTING: return Rez.Strings.Connecting;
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
