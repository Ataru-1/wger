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
//! the relay server, if one is set. To the server goes one request at a time: each one leaves my
//! latest sealed message there and brings back the friend's. The server cannot read them.
class Link {
    // The same at rest, in a run and after a tap: the rhythm should not tell the server anything
    private const POLL_MS = 2500;
    private const MEET_MS = 500;
    private const POLL_DIRECT_MS = 20000; // only keeps our place on the server
    private const MAX_WAIT_MS = 30000;
    private const STALE_MS = 15000;
    private const TAP_GIVE_UP_MS = 35000;
    private const DIRECT_TAP_MS = 4000;
    private const LOST_REQUEST_MS = 90000;

    //! False until we have heard of the friend
    var hasFriend as Boolean = false;
    var friendName as String = "";
    var route as Number = Route.NONE;

    private var _friend as Friend? = null;
    private var _direct as DirectLink? = null;
    private var _session as ServerSession? = null;
    private var _friendHr as Number? = null;
    private var _friendAt as Number = 0;

    private var _status as Number = LinkStatus.CONNECTING; // of the server connection, or why there is no friend
    private var _url as String = "";
    private var _name as String = "";
    private var _deviceId as String;

    private var _inFlight as Boolean = false;
    private var _request as Number = 0; // number of the last request. Answers to others are ignored.
    private var _requestTapId as Number = 0;
    private var _sentAt as Number = 0;
    private var _nextAt as Number = 0;
    private var _errors as Number = 0;

    private var _tapId as Number;
    private var _tapRate as Number = 0;
    private var _tapBeats as Array<Number>? = null; // null: no tap is waiting for the friend
    private var _tapAt as Number = 0;
    private var _sentShown as Boolean = false;
    private var _notice as ResourceId? = null;
    private var _ackId as Number = 0; // the last tap I got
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
        dropRequest();
        _url = PhoneSettings.serverUrl();
        _name = PhoneSettings.myName();
        _errors = 0;
        _nextAt = System.getTimer();
        _status = LinkStatus.CONNECTING;
        hasFriend = false;
        route = Route.NONE;
        _friendHr = null;
        _tapBeats = null;
        _pulse = null;
        _ackId = 0;
        _played = [] as Array<Number>;
        var friend = Friends.getActive();
        _friend = friend;
        _session = null;
        friendName = "";
        if (friend != null) {
            friendName = friend.name;
            _direct = new DirectLink(friend.root, _name, _nextAt);
            _session = new ServerSession(friend.serverRoot, _deviceId);
        } else if (Friends.load().size() > 0) {
            _status = LinkStatus.PICK_FRIEND;
        } else {
            _status = PhoneSettings.read("pairCode").length() > 0 ? LinkStatus.BAD_CODE : LinkStatus.NO_FRIENDS;
        }
    }

    //! Nothing is sent or received until reload(). Pairing needs the radio for itself.
    function pause() as Void {
        stopDirect();
        dropRequest();
        _friend = null;
        _session = null;
        hasFriend = false;
    }

    private function dropRequest() as Void {
        _request++;
        if (_inFlight) {
            _inFlight = false;
            Communications.cancelAllRequests();
        }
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
        _tapBeats = beats;
        _tapAt = System.getTimer();
        _sentShown = false;
        _notice = Rez.Strings.Sending;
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

    function tick(now as Number, hr as Number?) as Void {
        if (_tapBeats != null && now - _tapAt > TAP_GIVE_UP_MS) {
            finishTap(Rez.Strings.NotSent);
        }
        var direct = _direct;
        if (direct == null) {
            return; // no friend yet
        }
        direct.tick(now, hr, _tapRate, _tapBeats != null ? _tapId : 0);
        readDirect(direct, now);
        if (hasServer()) {
            tickServer(now, hr);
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
            receivePulse(direct.tapId, direct.tapRate, [] as Array<Number>);
        }
        if (_tapBeats != null && direct.ackId == _tapId) {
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
        _tapBeats = null;
        _notice = notice;
    }

    //! The same tap may arrive by both routes, and several times. Play each id once.
    private function receivePulse(id as Number, hr as Number, beats as Array<Number>) as Void {
        _ackId = id;
        if (_played.indexOf(id) >= 0) {
            return;
        }
        _played.add(id);
        if (_played.size() > 8) {
            _played = _played.slice(1, null) as Array<Number>;
        }
        if (validRate(hr) != null) {
            _pulse = { "hr" => hr, "beats" => beats };
        }
    }

    private function tickServer(now as Number, hr as Number?) as Void {
        if (_url.find("https://") != 0) {
            _status = LinkStatus.NO_SERVER;
            return;
        }
        if (_inFlight) {
            if (now - _sentAt > LOST_REQUEST_MS) {
                dropRequest(); // the answer never came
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
        send(now, hr);
    }

    private function send(now as Number, hr as Number?) as Void {
        var friend = _friend;
        var session = _session;
        if (friend == null || session == null) {
            return;
        }
        var mail = new Mail();
        mail.rate = hr == null ? 0 : hr;
        mail.name = _name;
        mail.ackId = _ackId;
        var beats = _tapBeats;
        _requestTapId = 0;
        // Near each other the radio delivers the tap. If that takes long, use both ways.
        if (beats != null && !(isDirect() && now - _tapAt < DIRECT_TAP_MS)) {
            _requestTapId = _tapId;
            mail.tapId = _tapId;
            mail.tapRate = _tapRate;
            mail.beats = beats;
        }
        _inFlight = true;
        _request++;
        _sentAt = now;
        _nextAt = now + (isDirect() && beats == null ? POLL_DIRECT_MS : POLL_MS);
        Communications.makeWebRequest(_url + "/v1/sync", {
            "room" => friend.room,
            "id" => _deviceId,
            "blob" => session.seal(mail, now)
        }, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => { "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
            :context => _request
        }, method(:onResponse));
    }

    function onResponse(code as Number, data as Null or Dictionary or String, request as Object) as Void {
        if (!(request instanceof Number) || request != _request) {
            return; // dropped, perhaps from before another friend was chosen
        }
        _inFlight = false;
        var now = System.getTimer();
        if (code == 200 && data instanceof Dictionary) {
            _errors = 0;
            _status = LinkStatus.OK;
            readFriend(data["friend"], now);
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
        var tapWaits = _tapBeats != null && _requestTapId == _tapId;
        if (!(friend instanceof Dictionary)) {
            if (isFriendStale()) {
                hasFriend = false;
            }
            if (tapWaits && !isDirect()) { // else the radio may still deliver it
                finishTap(Rez.Strings.NoFriend);
            }
            return;
        }
        if (tapWaits && !_sentShown) {
            _sentShown = true;
            _notice = Rez.Strings.Sent;
        }
        var id = friend["id"];
        var blob = friend["blob"];
        var age = friend["age"];
        var session = _session;
        if (session == null || !(id instanceof String) || !(blob instanceof String)
            || !(age instanceof Number) || age < 0) {
            return;
        }
        var mail = session.open(id, blob, now);
        if (session.isMeeting && !isDirect()) {
            _nextAt = now + MEET_MS;
        }
        if (mail == null) {
            return; // the same as before, or not genuine: what we have gets old and disappears
        }
        if (_tapBeats != null && mail.ackId == _tapId) {
            finishTap(Rez.Strings.Felt);
        }
        if (mail.tapId != 0) {
            receivePulse(mail.tapId, mail.tapRate, mail.beats);
        }
        var at = now - (age < STALE_MS / 1000 ? age * 1000 : STALE_MS);
        if (isDirect() || (hasFriend && at - _friendAt < 0)) {
            return; // the radio is quicker
        }
        learnName(mail.name);
        _friendHr = validRate(mail.rate);
        _friendAt = at;
        hasFriend = true;
        if (!isFriendStale()) {
            route = Route.PHONE;
        }
    }

    static function validRate(value as Object?) as Number? {
        if (value instanceof Number && value >= 25 && value <= 250) {
            return value;
        }
        return null;
    }

    function stop() as Void {
        stopDirect();
        dropRequest();
    }
}
