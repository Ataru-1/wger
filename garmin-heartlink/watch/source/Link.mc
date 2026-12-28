import Toybox.Application;
import Toybox.Communications;
import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.System;

module LinkStatus {
    const CONNECTING = 0;
    const NO_FRIENDS = 1;
    const NO_PHONE = 2;
    const NO_SERVER = 3;
    const BAD_CODE = 4;
    const ROOM_FULL = 5;
    const NO_RADIO = 6;
    const OK = 7;
    const PICK_FRIEND = 8;
}

//! How the friend's data reaches us now
module Route {
    const NONE = 0;
    const DIRECT = 1;
    const PHONE = 2;
}

//! Keeps in touch with the active friend: directly by radio when near, else through the phone and
//! the relay server, if one is set. To the server goes one request at a time: each one sends my
//! latest heart rate and brings back the friend's.
class Link {
    private const POLL_MS = 3000;
    private const POLL_RUN_MS = 2000;
    private const POLL_DIRECT_MS = 20000; // only keeps our place on the server
    private const MAX_WAIT_MS = 30000;
    private const STALE_MS = 15000;
    private const TAP_GIVE_UP_MS = 35000; // the server gives up after 30 s and says so
    private const DIRECT_TAP_MS = 4000;
    private const LOST_REQUEST_MS = 90000;

    //! False until we have heard of the friend
    var hasFriend as Boolean = false;
    var friendName as String = "";
    var route as Number = Route.NONE;

    private var _friend as Friend? = null;
    private var _direct as DirectLink? = null;
    private var _friendHr as Number? = null;
    private var _friendAt as Number = 0;

    private var _status as Number = LinkStatus.CONNECTING; // of the server connection, or why there is no friend
    private var _url as String = "";
    private var _name as String = "";
    private var _deviceId as String;

    private var _inFlight as Boolean = false;
    private var _sentAt as Number = 0;
    private var _nextAt as Number = 0;
    private var _errors as Number = 0;

    private var _tapId as Number;
    private var _tapRate as Number = 0;
    private var _tap as Dictionary<String, Object>? = null; // not yet confirmed by the friend
    private var _tapAt as Number = 0;
    private var _sentShown as Boolean = false;
    private var _notice as ResourceId? = null;
    private var _ack as Number? = null;
    private var _pulse as Dictionary? = null;
    private var _played as Array<Number> = [] as Array<Number>; // ids of the friend's last taps

    function initialize() {
        _deviceId = loadDeviceId();
        // Go on counting after a restart: the friend ignores an id it has already played
        var lastId = Application.Storage.getValue("tapId");
        if (lastId instanceof Number) {
            _tapId = lastId;
        } else {
            var bytes = Cryptography.randomBytes(2);
            _tapId = ((bytes[0] & 0x3F) << 8) | (bytes[1] & 0xFF);
        }
        reload();
    }

    //! A random id made on first start. It identifies the watch to the server and nothing else.
    private function loadDeviceId() as String {
        var stored = Application.Storage.getValue("deviceId");
        if (stored instanceof String) {
            return stored;
        }
        var id = Keys.toHex(Cryptography.randomBytes(8));
        Application.Storage.setValue("deviceId", id);
        return id;
    }

    //! Start over with the active friend and the current settings
    function reload() as Void {
        stopDirect();
        _url = PhoneSettings.serverUrl();
        _name = PhoneSettings.myName();
        _errors = 0;
        _nextAt = System.getTimer();
        _status = LinkStatus.CONNECTING;
        hasFriend = false;
        route = Route.NONE;
        _friendHr = null;
        _tap = null;
        _pulse = null;
        _ack = null;
        _played = [] as Array<Number>;
        var friend = Friends.getActive();
        _friend = friend;
        friendName = "";
        if (friend != null) {
            friendName = friend.name;
            _direct = new DirectLink(friend.root, _name, _nextAt);
        } else if (Friends.load().size() > 0) {
            _status = LinkStatus.PICK_FRIEND;
        } else {
            _status = PhoneSettings.read("pairCode").length() > 0 ? LinkStatus.BAD_CODE : LinkStatus.NO_FRIENDS;
        }
    }

    //! Nothing is sent or received until reload(). Pairing needs the radio for itself.
    function pause() as Void {
        stopDirect();
        _friend = null;
        hasFriend = false;
    }

    private function stopDirect() as Void {
        var direct = _direct;
        _direct = null;
        if (direct != null) {
            direct.radio.stop();
        }
    }

    private function hasServer() as Boolean {
        return _url.length() > 0;
    }

    private function isDirect() as Boolean {
        var direct = _direct;
        return direct != null && direct.isActive(System.getTimer());
    }

    function getStatus() as Number {
        var direct = _direct;
        if (direct == null) {
            return _status;
        }
        if (isDirect()) {
            return LinkStatus.OK;
        }
        if (hasServer()) {
            return _status;
        }
        return direct.radio.failures >= 3 ? LinkStatus.NO_RADIO : LinkStatus.OK;
    }

    //! Friend's rate, or null when there is none newer than 15 seconds. Never a guess.
    function getFriendRate() as Number? {
        return isFriendStale() ? null : _friendHr;
    }

    function isFriendStale() as Boolean {
        return !hasFriend || System.getTimer() - _friendAt > STALE_MS;
    }

    //! Send my pulse to the friend. False if there is no way to; the status says why.
    function sendTap(hr as Number, beats as Array<Number>) as Boolean {
        if (!isDirect() && (!hasServer() || getStatus() == LinkStatus.NO_PHONE || _friend == null)) {
            return false;
        }
        _tapId = _tapId % DirectMessage.MAX_TAP_ID + 1;
        Application.Storage.setValue("tapId", _tapId);
        _tapRate = hr;
        _tap = { "id" => _tapId, "hr" => hr, "beats" => beats } as Dictionary<String, Object>;
        _tapAt = System.getTimer();
        _sentShown = false;
        _notice = Rez.Strings.Sending;
        if (_errors == 0 && !isDirect()) {
            _nextAt = _tapAt;
        }
        return true;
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
            finishTap(Rez.Strings.NotSent);
        }
        var direct = _direct;
        if (direct == null) {
            return; // no friend yet
        }
        direct.tick(now, hr, _tapRate, _tap != null ? _tapId : 0);
        readDirect(direct, now);
        if (hasServer()) {
            tickServer(now, hr, running);
        }
        if (isFriendStale()) {
            route = Route.NONE;
        }
    }

    private function readDirect(direct as DirectLink, now as Number) as Void {
        if (!direct.isActive(now)) {
            if (route == Route.DIRECT) {
                route = Route.NONE;
                _nextAt = now; // out of range: ask the server at once, before the rate gets old
            }
            return;
        }
        route = Route.DIRECT;
        hasFriend = true;
        _friendHr = validRate(direct.rate);
        _friendAt = direct.heardAt as Number;
        learnName(direct.name);
        if (direct.tapId != 0) {
            receivePulse(direct.tapId, { "hr" => direct.tapRate });
        }
        if (_tap != null && direct.ackId == _tapId) {
            finishTap(Rez.Strings.Felt);
        }
    }

    private function learnName(name as String) as Void {
        if (name.length() == 0 || name.equals(friendName)) {
            return;
        }
        friendName = name;
        var friend = _friend;
        if (friend != null) {
            Friends.rename(friend.id, name);
        }
    }

    private function finishTap(notice as ResourceId) as Void {
        _tap = null;
        _notice = notice;
    }

    //! The same tap may arrive by both routes, and several times. Play each id once.
    private function receivePulse(id as Number, pulse as Dictionary) as Void {
        if (_played.indexOf(id) >= 0) {
            return;
        }
        _played.add(id);
        if (_played.size() > 8) {
            _played = _played.slice(1, null) as Array<Number>;
        }
        if (validRate(pulse["hr"]) != null) {
            _pulse = pulse;
        }
    }

    private function tickServer(now as Number, hr as Number?, running as Boolean) as Void {
        if (_url.find("https://") != 0) {
            _status = LinkStatus.NO_SERVER;
            return;
        }
        if (_inFlight) {
            if (now - _sentAt > LOST_REQUEST_MS) {
                _inFlight = false; // the answer never came
                Communications.cancelAllRequests();
            }
            return;
        }
        if (now - _nextAt < 0) {
            return;
        }
        if (!System.getDeviceSettings().phoneConnected) {
            _status = LinkStatus.NO_PHONE;
            _nextAt = now + POLL_MS;
            return;
        }
        send(now, hr, running);
    }

    private function send(now as Number, hr as Number?, running as Boolean) as Void {
        var friend = _friend;
        if (friend == null) {
            return;
        }
        var body = {
            "code" => friend.room,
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
        // Near each other the radio delivers the tap. If that takes long, use both ways.
        var tapByRadio = isDirect() && now - _tapAt < DIRECT_TAP_MS;
        if (tap != null && !tapByRadio) {
            body.put("tap", tap);
        }
        _inFlight = true;
        _sentAt = now;
        _nextAt = now + (running ? POLL_RUN_MS : POLL_MS);
        if (isDirect() && tap == null) {
            _nextAt = now + POLL_DIRECT_MS;
        }
        Communications.makeWebRequest(_url + "/v1/sync", body, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => { "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
            :context => friend.room
        }, method(:onResponse));
    }

    function onResponse(code as Number, data as Null or Dictionary or String, room as Object) as Void {
        _inFlight = false;
        var now = System.getTimer();
        var friend = _friend;
        if (friend == null || !friend.room.equals(room)) {
            return; // the answer is about a friend who is not active any more
        }
        if (code == 200 && data instanceof Dictionary) {
            _errors = 0;
            _status = LinkStatus.OK;
            readFriend(data["friend"], now);
            readTapState(data["tap"]);
            readPulse(data["pulse"], now);
            return;
        }
        if (_errors < 4) {
            _errors++;
        }
        var wait = POLL_MS << _errors;
        _nextAt = now + (wait < MAX_WAIT_MS ? wait : MAX_WAIT_MS);
        if (code == Communications.BLE_CONNECTION_UNAVAILABLE) {
            _status = LinkStatus.NO_PHONE;
        } else if (code == 409) {
            _status = LinkStatus.ROOM_FULL;
        } else {
            _status = LinkStatus.NO_SERVER;
        }
    }

    private function readFriend(friend as Object?, now as Number) as Void {
        if (isDirect()) {
            return; // the radio is quicker
        }
        if (!(friend instanceof Dictionary)) {
            if (isFriendStale()) {
                hasFriend = false;
            }
            return;
        }
        var age = friend["age"];
        var at = now - ((age instanceof Number) ? age * 1000 : STALE_MS);
        if (hasFriend && at - _friendAt < 0) {
            return; // we have just heard something newer by radio
        }
        var name = friend["name"];
        if (name instanceof String) {
            learnName(name);
        }
        _friendHr = validRate(friend["hr"]);
        _friendAt = at;
        hasFriend = true;
        if (!isFriendStale()) {
            route = Route.PHONE;
        }
    }

    private function readTapState(tap as Object?) as Void {
        if (_tap == null || !(tap instanceof Dictionary)) {
            return;
        }
        var id = tap["id"];
        var state = tap["state"];
        if (!(id instanceof Number) || id != _tapId || !(state instanceof String)) {
            return;
        }
        if (state.equals("felt")) {
            finishTap(Rez.Strings.Felt);
        } else if (state.equals("queued")) {
            if (!_sentShown) {
                _sentShown = true;
                _notice = Rez.Strings.Sent;
            }
        } else if (!isDirect()) { // else the radio may still deliver it
            finishTap(state.equals("nofriend") ? Rez.Strings.NoFriend : Rez.Strings.NotSent);
        }
    }

    private function readPulse(pulse as Object?, now as Number) as Void {
        if (!(pulse instanceof Dictionary)) {
            return;
        }
        var id = pulse["id"];
        if (!(id instanceof Number)) {
            return;
        }
        // The server repeats a pulse until it sees my ack
        if (_ack == null || id != _ack) {
            _ack = id;
            _nextAt = now + 500; // soon: the friend is waiting to see it
        }
        receivePulse(id, pulse);
    }

    static function validRate(value as Object?) as Number? {
        if (value instanceof Number && value >= 25 && value <= 250) {
            return value;
        }
        return null;
    }

    function stop() as Void {
        stopDirect();
        Communications.cancelAllRequests();
    }
}
