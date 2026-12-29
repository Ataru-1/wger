import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Notifications;
import Toybox.System;
import Toybox.Time;

//! Garmin allows one background event, and at most every 5 minutes. The move reminder and sharing
//! while closed use it together.
(:background)
module Schedule {
    const KEY = "event"; // seconds between two events, 0 = none
    const SHARE_SECONDS = 300;
    const MOVE_SECONDS = 3600;

    function update(isAppClosed as Boolean) as Void {
        var isSharing = isAppClosed && Closed.isOn();
        Application.Storage.setValue(Closed.ACTIVE, isSharing ? 1 : 0);
        var seconds = isSharing ? SHARE_SECONDS : (MoveReminder.isAlways() ? MOVE_SECONDS : 0);
        var known = Application.Storage.getValue(KEY);
        if (known instanceof Number && known == seconds) {
            return; // or opening the app would start the hour again
        }
        try {
            if (seconds == 0) {
                Background.deleteTemporalEvent();
            } else {
                Background.registerForTemporalEvent(new Time.Duration(seconds));
            }
            Application.Storage.setValue(KEY, seconds);
        } catch (e) {
            Application.Storage.setValue(KEY, -1); // try again next time
        }
    }
}

//! One run of the background part: leave my last pulse for every friend and take what they have left.
//! It has 30 seconds. Whatever fails is simply tried again in the next run.
(:background)
class ClosedRun {
    private const LAST_START_MS = 15000; // no second request after this

    private var _startedAt as Number;
    private var _myId as String = "";
    private var _boxes as Array<ClosedBox> = [] as Array<ClosedBox>;
    private var _first as Number = 0;
    private var _left as Number = 0;
    private var _rate as Number = 0;
    private var _rateAt as Number = 0;

    function initialize() {
        _startedAt = System.getTimer();
    }

    function start() as Void {
        var list = Application.Storage.getValue(Closed.LIST);
        var myId = Application.Storage.getValue(Closed.DEVICE);
        if (!(list instanceof Array) || list.size() == 0 || !(myId instanceof String)
            || !System.getDeviceSettings().phoneConnected) {
            Background.exit(null);
            return;
        }
        _myId = myId;
        for (var i = 0; i < list.size(); i++) {
            var item = list[i] as Array;
            _boxes.add(new ClosedBox(item[0] as String, item[1] as String, item[2] as Boolean, item[3] as String, Keys.fromHex(item[4] as String)));
        }
        readRate();
        _left = Closed.places(_boxes.size()) <= Closed.BATCH ? 1 : 2;
        send();
    }

    //! The newest value the watch has saved, with the time it was measured
    private function readRate() as Void {
        var now = Closed.clock();
        var history = ActivityMonitor.getHeartRateHistory(10, true);
        for (var i = 0; i < 10; i++) {
            var sample = history.next();
            if (sample == null) {
                return;
            }
            var bpm = sample.heartRate;
            var when = sample.when;
            if (bpm != null && bpm >= 25 && bpm <= 250 && when != null && Closed.isRecent(when.value(), now)) {
                _rate = bpm;
                _rateAt = when.value();
                return;
            }
        }
    }

    private function send() as Void {
        var number = Closed.reserve(1);
        if (_left == 2) {
            _first = number % 2 == 0 ? 0 : Closed.BATCH; // if there is no time for both, take turns
        } else if (_boxes.size() > Closed.BATCH) {
            _first = Closed.BATCH - _first;
        }
        _left--;
        var noise = Keys.fromHex(Application.Storage.getValue(Closed.NOISE) as String);
        var size = Closed.places(_boxes.size());
        size = size > Closed.BATCH ? Closed.BATCH : size;
        var mail = [] as Array<String>;
        for (var place = _first; place < _first + size; place++) {
            mail.add(place < _boxes.size()
                ? _boxes[place].seal(_myId, number, _rate, _rateAt, Closed.clock())
                : Closed.filler(noise, place));
        }
        Communications.makeWebRequest((Application.Storage.getValue(Closed.URL) as String) + "/v1/later", {
            "id" => _myId,
            "mail" => mail
        }, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => { "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:onResponse));
    }

    function onResponse(code as Number, data as Null or Dictionary or String) as Void {
        var mail = code == 200 && data instanceof Dictionary ? data["mail"] : null;
        if (mail instanceof Array && Closed.isSet(Closed.ACTIVE)) { // else the app was opened just now
            for (var i = 0; i < mail.size() && _first + i < _boxes.size(); i++) {
                receive(_boxes[_first + i], mail[i]);
            }
        }
        if (_left > 0 && code == 200 && System.getTimer() - _startedAt < LAST_START_MS) {
            send();
        } else {
            Background.exit(null);
        }
    }

    private function receive(box as ClosedBox, answer as Object?) as Void {
        var now = Closed.clock();
        var news = box.read(answer, _myId, now);
        if (news == null) {
            return;
        }
        var hasTap = box.hasNewTap(news, now);
        if (hasTap && MoveReminder.isQuietTime()) {
            return; // asleep or Do Not Disturb: it stays on the server until it is too old
        }
        box.accept(news, now);
        if (hasTap && (Toybox has :Notifications)) {
            // Plain text: resources of the app are not loaded here
            Notifications.showNotification(box.name.length() > 0 ? box.name : "Your friend", "sent you a heart pulse", { :dismissPrevious => false });
        }
    }
}
