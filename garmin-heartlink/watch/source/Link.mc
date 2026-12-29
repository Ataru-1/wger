import Toybox.Application;
import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.StringUtil;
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
}

//! Keeps in touch with all friends at once: directly by radio when near, else through the phone and
//! the relay server, if one is set. Every friend gets my pulse, unless I have paused that. Which
//! friend I view only decides whose heart is on the screen, and nobody is told.
class Link {
    var friends as Array<FriendLink> = [] as Array<FriendLink>;
    //! The friend on the screen
    var viewed as FriendLink? = null;

    private var _direct as DirectLink;
    private var _server as ServerLink;
    private var _closed as ClosedLink;
    private var _myId as String;
    private var _myNumber as Number;
    private var _myName as Array<Number> = [] as Array<Number>;
    private var _hasRadio as Boolean = true;

    function initialize() {
        var now = System.getTimer();
        _myId = loadRandom(Closed.DEVICE, 8);
        _myNumber = Friends.myNumber();
        _direct = new DirectLink(_myNumber, now);
        var noise = Keys.fromHex(loadRandom(Closed.NOISE, 16));
        _server = new ServerLink(_myId, noise, _myNumber);
        _closed = new ClosedLink(_myId, noise);
        refresh();
    }

    //! Random bytes made on first start. The device id identifies the watch to the server.
    private function loadRandom(key as String, size as Number) as String {
        var stored = Application.Storage.getValue(key);
        if (stored instanceof String) {
            return stored;
        }
        var text = Keys.toHex(Cryptography.randomBytes(size));
        Application.Storage.setValue(key, text);
        return text;
    }

    //! Take over changes in the friend list and the settings. Friends that stay are not interrupted.
    function refresh() as Void {
        var list = Friends.load();
        var links = [] as Array<FriendLink>;
        var viewedId = Friends.getViewed();
        viewed = null;
        for (var i = 0; i < list.size(); i++) {
            var link = find(list[i].id);
            if (link != null && link.friend.room.equals(list[i].room)) {
                link.friend = list[i];
            } else {
                link = new FriendLink(list[i], _direct.sender, _myId);
            }
            if (link.friend.isPaused) {
                link.dropTap();
            }
            links.add(link);
            if (i == 0 || link.friend.id.equals(viewedId)) {
                viewed = link;
            }
        }
        friends = links;
        _myName = PhoneSettings.myName().toUtf8Array();
        _server.reset(PhoneSettings.serverUrl(), links, System.getTimer());
        _closed.reset(PhoneSettings.serverUrl(), links, System.getTimer());
    }

    //! Null after the friend was removed
    function find(id as String) as FriendLink? {
        for (var i = 0; i < friends.size(); i++) {
            if (friends[i].friend.id.equals(id)) {
                return friends[i];
            }
        }
        return null;
    }

    //! Pairing needs the radio for itself. The server goes on.
    function setRadio(isOn as Boolean) as Void {
        _hasRadio = isOn;
        if (!isOn) {
            _direct.stop();
        }
    }

    //! About the friend on the screen, or why there is none
    function getStatus() as Number {
        var link = viewed;
        if (link == null) {
            return PhoneSettings.read("pairCode").length() > 0 ? LinkStatus.BAD_CODE : LinkStatus.NO_FRIENDS;
        }
        if (link.isDirect(System.getTimer())) {
            return LinkStatus.OK;
        }
        if (_server.isOn()) {
            return link.isRoomFull ? LinkStatus.ROOM_FULL : _server.status;
        }
        if (_direct.failures >= 3) {
            return LinkStatus.NO_RADIO;
        }
        // Friends by a shared code tell each other over the server where they transmit
        return link.friend.number == 0 ? LinkStatus.NO_SERVER : LinkStatus.OK;
    }

    //! Send my pulse to a friend. False if there is no way to; the status says why.
    function sendTap(link as FriendLink, hr as Number, beats as Array<Number>) as Boolean {
        var now = System.getTimer();
        if (link.isStale(now) && link.isClosedOn() && _server.isOn()) {
            link.sendTap(hr, beats, now);
            link.leaveTap();
            return true;
        }
        if (!link.isNear(now) && (!_server.isOn() || _server.status == LinkStatus.NO_PHONE)) {
            return false;
        }
        link.sendTap(hr, beats, now);
        return true;
    }

    //! Text about the last tap, once
    function takeNotice() as String? {
        var result = null as String?;
        for (var i = 0; i < friends.size(); i++) {
            var notice = friends[i].notice;
            if (notice != null) {
                result = notice;
                friends[i].notice = null;
            }
        }
        return result;
    }

    //! A pulse that a friend has just sent, once
    function takePulse() as Pulse? {
        for (var i = 0; i < friends.size(); i++) {
            var pulse = friends[i].pulse;
            if (pulse != null) {
                friends[i].pulse = null;
                return pulse;
            }
        }
        return null;
    }

    function tick(now as Number, myRate as Number?, myPace as Number?) as Void {
        var canUseRadio = false;
        for (var i = 0; i < friends.size(); i++) {
            if (friends[i].tick(now)) {
                _server.hurry();
            }
            canUseRadio = canUseRadio || friends[i].friend.number != 0;
        }
        if (!canUseRadio) {
            _direct.stop();
        } else if (_hasRadio) {
            _direct.tick(now, friends, viewed, myRate, myPace, _myName);
        }
        _server.tick(now, myRate, myPace, _myName);
        if (!_server.isBusy()) {
            _closed.tick(now, myRate); // at most one message per tick in all
        }
    }

    function stop() as Void {
        _direct.stop();
        _server.stop();
        _closed.stop();
    }
}
