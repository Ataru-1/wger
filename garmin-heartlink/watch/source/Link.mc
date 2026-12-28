import Toybox.Application;
import Toybox.Communications;
import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.System;

module LinkStatus {
    const CONNECTING = 0;
    const NOT_SET_UP = 1;
    const NO_PHONE = 2;
    const NO_SERVER = 3;
    const BAD_CODE = 4;
    const ROOM_FULL = 5;
    const OK = 6;
}

//! Talks to the relay server through the phone. One request at a time: each one sends my latest
//! heart rate and brings back the friend's.
class Link {
    private const POLL_MS = 3000;
    private const POLL_RUN_MS = 2000;
    private const MAX_WAIT_MS = 30000;
    private const STALE_MS = 15000;
    private const TAP_GIVE_UP_MS = 30000;
    private const LOST_REQUEST_MS = 90000;

    var status as Number = LinkStatus.CONNECTING;
    //! False until the server has reported a friend in the room
    var hasFriend as Boolean = false;
    var friendName as String = "";

    private var _friendHr as Number? = null;
    private var _friendAt as Number = 0;

    private var _url as String = "";
    private var _code as String = "";
    private var _name as String = "";
    private var _deviceId as String;

    private var _inFlight as Boolean = false;
    private var _sentAt as Number = 0;
    private var _nextAt as Number = 0;
    private var _errors as Number = 0;

    private var _tapId as Number;
    private var _tap as Dictionary<String, Object>? = null; // not yet confirmed by the server
    private var _tapAt as Number = 0;
    private var _waitFelt as Boolean = false;
    private var _notice as ResourceId? = null;
    private var _ack as Number? = null;
    private var _pulse as Dictionary? = null;

    function initialize() {
        _deviceId = loadDeviceId();
        // Start at a random id, so that a restarted app does not reuse one the server knows
        _tapId = randomNumber();
        _nextAt = System.getTimer();
        loadSettings();
    }

    //! A random id made on first start. It identifies the watch to the server and nothing else.
    private function loadDeviceId() as String {
        var stored = Application.Storage.getValue("deviceId");
        if (stored instanceof String) {
            return stored;
        }
        var bytes = Cryptography.randomBytes(8);
        var id = "";
        for (var i = 0; i < bytes.size(); i++) {
            id += (bytes[i] & 0xFF).format("%02x");
        }
        Application.Storage.setValue("deviceId", id);
        return id;
    }

    private function randomNumber() as Number {
        var bytes = Cryptography.randomBytes(3);
        return ((bytes[0] & 0xFF) << 16) + ((bytes[1] & 0xFF) << 8) + (bytes[2] & 0xFF) + 1;
    }

    function loadSettings() as Void {
        _url = readSetting("serverUrl");
        _code = readSetting("pairCode");
        _name = readSetting("myName");
        if (_name.length() > 12) {
            _name = _name.substring(0, 12) as String;
        }
        while (_url.length() > 0 && "/".equals(_url.substring(_url.length() - 1, _url.length()))) {
            _url = _url.substring(0, _url.length() - 1) as String;
        }
        _errors = 0;
        _nextAt = System.getTimer();
        hasFriend = false;
        _friendHr = null;
        status = isSetUp() ? LinkStatus.CONNECTING : LinkStatus.NOT_SET_UP;
    }

    private function readSetting(key as String) as String {
        var value = Application.Properties.getValue(key);
        if (!(value instanceof String)) {
            return "";
        }
        // Typing on a phone easily adds a space at the end
        var text = value as String;
        while (text.length() > 0 && " ".equals(text.substring(text.length() - 1, text.length()))) {
            text = text.substring(0, text.length() - 1) as String;
        }
        return text;
    }

    private function isSetUp() as Boolean {
        return _url.find("https://") == 0 && _code.length() >= 16;
    }

    //! Friend's rate, or null when there is none newer than 15 seconds. Never a guess.
    function getFriendRate() as Number? {
        return isFriendStale() ? null : _friendHr;
    }

    function isFriendStale() as Boolean {
        return !hasFriend || System.getTimer() - _friendAt > STALE_MS;
    }

    //! Queue my pulse for the friend
    function sendTap(hr as Number, beats as Array<Number>) as Void {
        if (status == LinkStatus.NOT_SET_UP || status == LinkStatus.NO_PHONE) {
            return; // the status line already says why
        }
        _tapId++;
        _tap = { "id" => _tapId, "hr" => hr, "beats" => beats } as Dictionary<String, Object>;
        _tapAt = System.getTimer();
        _waitFelt = false;
        _notice = Rez.Strings.Sending;
        if (_errors == 0) {
            _nextAt = _tapAt;
        }
    }

    //! Text about the last tap, once
    function takeNotice() as ResourceId? {
        var result = _notice;
        _notice = null;
        return result;
    }

    //! A pulse the friend has just sent, once
    function takePulse() as Dictionary? {
        var result = _pulse;
        _pulse = null;
        return result;
    }

    function tick(now as Number, hr as Number?, running as Boolean) as Void {
        if (_tap != null && now - _tapAt > TAP_GIVE_UP_MS) {
            _tap = null;
            _notice = Rez.Strings.NotSent;
        }
        if (_inFlight) {
            if (now - _sentAt > LOST_REQUEST_MS) {
                _inFlight = false; // the answer never came
                Communications.cancelAllRequests();
            }
            return;
        }
        if (now - _nextAt < 0 || !isSetUp()) {
            return;
        }
        if (!System.getDeviceSettings().phoneConnected) {
            status = LinkStatus.NO_PHONE;
            _nextAt = now + POLL_MS;
            return;
        }
        send(now, hr, running);
    }

    private function send(now as Number, hr as Number?, running as Boolean) as Void {
        var body = {
            "code" => _code,
            "id" => _deviceId,
            "name" => _name
        } as Dictionary<Object, Object>;
        if (hr != null) {
            body.put("hr", hr);
        }
        var ack = _ack;
        if (ack != null) {
            body.put("ack", ack);
        }
        var tap = _tap;
        if (tap != null) {
            body.put("tap", tap);
        }
        _inFlight = true;
        _sentAt = now;
        _nextAt = now + (running ? POLL_RUN_MS : POLL_MS);
        Communications.makeWebRequest(_url + "/v1/sync", body, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => { "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:onResponse));
    }

    function onResponse(code as Number, data as Null or Dictionary or String) as Void {
        _inFlight = false;
        var now = System.getTimer();
        if (code == 200 && data instanceof Dictionary) {
            _errors = 0;
            status = LinkStatus.OK;
            readFriend(data["friend"], now);
            readTapState(data["tap"]);
            readPulse(data["pulse"]);
            return;
        }
        if (_errors < 4) {
            _errors++;
        }
        var wait = POLL_MS << _errors;
        _nextAt = now + (wait < MAX_WAIT_MS ? wait : MAX_WAIT_MS);
        if (code == Communications.BLE_CONNECTION_UNAVAILABLE) {
            status = LinkStatus.NO_PHONE;
        } else if (code == 400) {
            status = LinkStatus.BAD_CODE;
        } else if (code == 409) {
            status = LinkStatus.ROOM_FULL;
        } else {
            status = LinkStatus.NO_SERVER;
        }
    }

    private function readFriend(friend as Object?, now as Number) as Void {
        if (!(friend instanceof Dictionary)) {
            hasFriend = false;
            _friendHr = null;
            return;
        }
        var name = friend["name"];
        friendName = (name instanceof String) ? name : "";
        _friendHr = validRate(friend["hr"]);
        var age = friend["age"];
        _friendAt = now - ((age instanceof Number) ? age * 1000 : STALE_MS);
        hasFriend = true;
    }

    private function readTapState(tap as Object?) as Void {
        if (!(tap instanceof Dictionary)) {
            return;
        }
        var id = tap["id"];
        if (!(id instanceof Number) || id != _tapId) {
            return;
        }
        var state = tap["state"];
        if (!(state instanceof String)) {
            return;
        }
        if (_tap != null) {
            _tap = null;
            _waitFelt = true;
            _notice = Rez.Strings.Sent;
        }
        if (_waitFelt && !state.equals("queued")) {
            _waitFelt = false;
            if (state.equals("felt")) {
                _notice = Rez.Strings.Felt;
            } else if (state.equals("nofriend")) {
                _notice = Rez.Strings.NoFriend;
            } else {
                _notice = Rez.Strings.NotSent;
            }
        }
    }

    private function readPulse(pulse as Object?) as Void {
        if (!(pulse instanceof Dictionary)) {
            return;
        }
        var id = pulse["id"];
        // The server repeats a pulse until it sees my ack: play each id once
        if (!(id instanceof Number) || (_ack != null && id == _ack)) {
            return;
        }
        _ack = id;
        _nextAt = System.getTimer() + 500; // acknowledge soon: the friend is waiting to see it
        if (validRate(pulse["hr"]) != null) {
            _pulse = pulse;
        }
    }

    static function validRate(value as Object?) as Number? {
        if (value instanceof Number && value >= 25 && value <= 250) {
            return value;
        }
        return null;
    }

    function stop() as Void {
        Communications.cancelAllRequests();
    }
}
