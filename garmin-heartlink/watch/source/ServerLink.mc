import Toybox.Communications;
import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.System;

//! Exchanges sealed messages with all friends through the phone and the relay server.
//!
//! One request carries the messages for several friends: 2 or 4, never another number, the empty
//! places filled with random ones. With more than 4 friends the requests take turns.
//! Sealing and opening is done one message per timer tick, so the heart never has to wait for it.
class ServerLink {
    // The same at rest, in a run and after a tap: the rhythm should not tell the server anything
    private const POLL_MS = 2500;
    private const MEET_MS = 500;
    private const NEAR_MS = 20000;  // everybody is in radio range: only keeps our place
    private const ALONE_MS = 10000; // nobody has answered for a while
    private const ALONE_AFTER_MS = 60000;
    private const MAX_WAIT_MS = 30000;
    private const LOST_REQUEST_MS = 90000;
    private const SMALL_BATCH = 2;
    private const BATCH = 4;
    private const ID_SIZE = 16;

    var status as Number = LinkStatus.CONNECTING;

    private var _url as String = "";
    private var _myId as String;
    private var _noise as ByteArray; // makes the rooms of nobody
    private var _myNumber as Number;

    private var _places as Array<FriendLink?> = [] as Array<FriendLink?>;
    private var _batch as Number = 0; // which part of _places is next
    private var _outbox as Array<String>? = null; // while a request is being put together
    private var _asked as Array<FriendLink?> = [] as Array<FriendLink?>;
    private var _inbox as Array<Array> = [] as Array<Array>; // answers not opened yet

    private var _isInFlight as Boolean = false;
    private var _request as Number = 0; // number of the last request. Answers to others are ignored.
    private var _sentAt as Number = 0;
    private var _nextAt as Number = 0;
    private var _answeredAt as Number = 0;
    private var _errors as Number = 0;

    function initialize(myId as String, noise as ByteArray, myNumber as Number) {
        _myId = myId;
        _noise = noise;
        _myNumber = myNumber;
    }

    function isOn() as Boolean {
        return _url.length() > 0;
    }

    //! Has messages to seal or open
    function isBusy() as Boolean {
        return _outbox != null || _inbox.size() > 0;
    }

    //! Start over with these friends. Nothing sealed before is sent any more.
    function reset(url as String, friends as Array<FriendLink>, now as Number) as Void {
        stop();
        if (!url.equals(_url)) {
            _url = url;
            _errors = 0;
            status = LinkStatus.CONNECTING;
        }
        _places = [] as Array<FriendLink?>;
        _places.addAll(friends);
        var size = SMALL_BATCH;
        while (size < friends.size()) {
            size = size == SMALL_BATCH ? BATCH : size + BATCH;
        }
        while (friends.size() > 0 && _places.size() < size) {
            _places.add(null);
        }
        _batch = 0;
        _nextAt = now;
        _answeredAt = now;
    }

    function stop() as Void {
        _request++;
        _outbox = null;
        _inbox = [] as Array<Array>;
        if (_isInFlight) {
            _isInFlight = false;
            Communications.cancelAllRequests();
        }
    }

    //! Ask earlier than planned: a friend has just left radio range
    function hurry() as Void {
        if (_errors == 0 && _sentAt + POLL_MS - _nextAt < 0) {
            _nextAt = _sentAt + POLL_MS;
        }
    }

    function tick(now as Number, myRate as Number?, myPace as Number?, myName as Array<Number>) as Void {
        if (_places.size() == 0 || !isOn()) {
            return;
        }
        if (_url.find("https://") != 0) {
            status = LinkStatus.NO_SERVER;
            return;
        }
        if (_isInFlight) {
            if (now - _sentAt > LOST_REQUEST_MS) {
                stop(); // the answer never came
            }
            return;
        }
        if (_inbox.size() > 0) {
            readNext(now);
            return;
        }
        var outbox = _outbox;
        if (outbox == null) {
            if (now - _nextAt < 0) {
                return;
            }
            if (!System.getDeviceSettings().phoneConnected) {
                status = LinkStatus.NO_PHONE;
                _nextAt = now + POLL_MS;
                return;
            }
            outbox = [] as Array<String>;
            _outbox = outbox;
            _asked = [] as Array<FriendLink?>;
        }
        var place = (_batch * BATCH + outbox.size()) % _places.size();
        outbox.add(makeEntry(place, now, myRate, myPace, myName));
        _asked.add(_places[place]);
        if (outbox.size() == BATCH || outbox.size() == _places.size()) {
            send(outbox, now);
        }
    }

    //! The name of a room and what to leave there
    private function makeEntry(place as Number, now as Number, myRate as Number?, myPace as Number?, myName as Array<Number>) as String {
        var link = _places[place];
        if (link != null) {
            return link.friend.room + link.makeMail(myRate, myPace, myName, _myNumber, now);
        }
        // Nobody. Without the keys this looks like any other message, and the room stays the same.
        var size = Envelope.IV_SIZE + Envelope.TEXT_SIZE + Envelope.TAG_SIZE;
        return Keys.toHex(Keys.derive(_noise, place).slice(0, 16)) + Envelope.toText(Cryptography.randomBytes(size));
    }

    private function send(outbox as Array<String>, now as Number) as Void {
        _outbox = null;
        _batch = (_batch + 1) % batches();
        _isInFlight = true;
        _request++;
        _sentAt = now;
        _nextAt = now + pause(now);
        Communications.makeWebRequest(_url + "/v1/sync", {
            "id" => _myId,
            "mail" => outbox
        }, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => { "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
            :context => _request
        }, method(:onResponse));
    }

    private function batches() as Number {
        return _places.size() <= BATCH ? 1 : _places.size() / BATCH;
    }

    //! Often while somebody far away listens, else only as often as the server needs to know us
    private function pause(now as Number) as Number {
        for (var i = 0; i < _places.size(); i++) {
            var link = _places[i];
            if (link != null && !link.isDirect(now)) {
                return now - _answeredAt > ALONE_AFTER_MS ? ALONE_MS / batches() : POLL_MS;
            }
        }
        return NEAR_MS / batches();
    }

    function onResponse(code as Number, data as Null or Dictionary or String, request as Object) as Void {
        if (!(request instanceof Number) || request != _request) {
            return; // dropped, perhaps from before a friend was removed
        }
        _isInFlight = false;
        var now = System.getTimer();
        var mail = code == 200 && data instanceof Dictionary ? data["mail"] : null;
        if (mail instanceof Array && mail.size() == _asked.size()) {
            _errors = 0;
            status = LinkStatus.OK;
            for (var i = 0; i < mail.size(); i++) {
                _inbox.add([_asked[i], mail[i], now] as Array);
            }
            return;
        }
        if (_errors < 4) {
            _errors++;
        }
        var wait = POLL_MS << _errors;
        _nextAt = now + (wait < MAX_WAIT_MS ? wait : MAX_WAIT_MS);
        status = code == Communications.BLE_CONNECTION_UNAVAILABLE ? LinkStatus.NO_PHONE : LinkStatus.NO_SERVER;
    }

    //! One answer: null = nobody there, "full", or the sender's id, the age in seconds and the message
    private function readNext(now as Number) as Void {
        var item = _inbox[0];
        _inbox = _inbox.slice(1, null) as Array<Array>;
        var link = item[0] as FriendLink?;
        var text = item[1];
        if (link == null) {
            return;
        }
        link.isRoomFull = text instanceof String && text.equals("full");
        if (text == null) {
            link.onNoMail(now);
        }
        if (!(text instanceof String) || text.length() != ID_SIZE + 2 + Envelope.LENGTH) {
            return;
        }
        var age = (text.substring(ID_SIZE, ID_SIZE + 2) as String).toNumber();
        if (age == null || age < 0) {
            return;
        }
        if (!link.isDirect(now)) {
            _answeredAt = now;
        }
        link.onMail(text.substring(0, ID_SIZE) as String, age, text.substring(ID_SIZE + 2, text.length()) as String, item[2] as Number);
        if (link.server.isMeeting && !link.isDirect(now) && now + MEET_MS - _nextAt < 0) {
            _nextAt = now + MEET_MS;
        }
    }
}
