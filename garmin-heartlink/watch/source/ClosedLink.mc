import Toybox.Application;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

//! The open app's part in sharing while closed: takes what friends with a closed app have left, and
//! leaves them my taps. One message is sealed or opened per timer tick.
class ClosedLink {
    // Not hurried by a tap: the rhythm should not tell the server anything
    private const AWAY_MS = 10000; // a friend is not live
    private const LIVE_MS = 60000;
    private const LOST_REQUEST_MS = 90000;
    private const RESERVE = 200;

    private var _myId as String;
    private var _noise as ByteArray;
    private var _url as String = "";
    private var _friends as Array<FriendLink> = [] as Array<FriendLink>;
    private var _first as Number = 0;
    private var _outbox as Array<String>? = null;
    private var _asked as Array<FriendLink?> = [] as Array<FriendLink?>;
    private var _inbox as Array<Array> = [] as Array<Array>;
    private var _isInFlight as Boolean = false;
    private var _request as Number = 0;
    private var _sentAt as Number = 0;
    private var _nextAt as Number = 0;
    private var _counter as Number = 0;
    private var _lastCounter as Number = -1;

    function initialize(myId as String, noise as ByteArray) {
        _myId = myId;
        _noise = noise;
    }

    //! Start over with these friends, and tell the background part about them
    function reset(url as String, friends as Array<FriendLink>, now as Number) as Void {
        stop();
        _url = url.find("https://") == 0 ? url : "";
        _friends = friends;
        _first = 0;
        _nextAt = now;
        var list = [] as Array<Application.PropertyValueType>;
        for (var i = 0; i < friends.size() && _url.length() > 0; i++) {
            var friend = friends[i].friend;
            var box = friends[i].closed;
            box.isPaused = friend.isPaused;
            list.add([friend.id, friend.name, friend.isPaused, box.room, Keys.toHex(ClosedKeys.root(friend))] as Array<Application.PropertyValueType>);
        }
        Application.Storage.setValue(Closed.LIST, list);
        Application.Storage.setValue(Closed.URL, _url);
    }

    function stop() as Void {
        _request++;
        _isInFlight = false;
        _outbox = null;
        _inbox = [] as Array<Array>;
    }

    function tick(now as Number, myRate as Number?) as Void {
        if (_friends.size() == 0 || _url.length() == 0) {
            return;
        }
        if (_isInFlight) {
            if (now - _sentAt > LOST_REQUEST_MS) {
                stop();
            }
            return;
        }
        if (_inbox.size() > 0) {
            var item = _inbox[0];
            _inbox = _inbox.slice(1, null) as Array<Array>;
            var link = item[0] as FriendLink?;
            if (link != null) {
                link.onClosedMail(item[1], _myId);
            }
            return;
        }
        var outbox = _outbox;
        if (outbox == null) {
            if (now - _nextAt < 0) {
                return;
            }
            var isAway = false;
            for (var i = 0; i < _friends.size(); i++) {
                _friends[i].checkClosed();
                isAway = isAway || _friends[i].isStale(now) || _friends[i].closed.tapId != 0;
            }
            _nextAt = now + (isAway || _first > 0 ? AWAY_MS : LIVE_MS);
            if (!System.getDeviceSettings().phoneConnected) {
                return;
            }
            outbox = [] as Array<String>;
            _outbox = outbox;
            _asked = [] as Array<FriendLink?>;
            if (_counter > _lastCounter) {
                _counter = Closed.reserve(RESERVE);
                _lastCounter = _counter + RESERVE - 1;
            }
        }
        var place = _first + outbox.size();
        var link = place < _friends.size() ? _friends[place] : null;
        var clock = Closed.clock();
        // Only with the option on do friends get a pulse that they may see later
        outbox.add(link == null ? Closed.filler(_noise, place)
            : link.closed.seal(_myId, _counter, myRate != null && Closed.isOn() ? myRate : 0, clock, clock));
        _asked.add(link);
        var places = Closed.places(_friends.size());
        if (outbox.size() == (places > Closed.BATCH ? Closed.BATCH : places)) {
            _counter++;
            _first = _first + Closed.BATCH < places ? _first + Closed.BATCH : 0;
            send(outbox, now);
        }
    }

    private function send(outbox as Array<String>, now as Number) as Void {
        _outbox = null;
        _isInFlight = true;
        _request++;
        _sentAt = now;
        Communications.makeWebRequest(_url + "/v1/later", {
            "id" => _myId,
            "mail" => outbox
        }, {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => { "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
            :context => _request
        }, method(:onResponse));
    }

    function onResponse(code as Number, data as Null or Dictionary or String, request as Object) as Void {
        if (!(request instanceof Number) || request != _request) {
            return;
        }
        _isInFlight = false;
        var mail = code == 200 && data instanceof Dictionary ? data["mail"] : null;
        if (mail instanceof Array && mail.size() == _asked.size()) {
            for (var i = 0; i < mail.size(); i++) {
                _inbox.add([_asked[i], mail[i]] as Array);
            }
        }
    }
}

//! From the friend's server key: key and room for messages while closed. Neither tells anything
//! about the live ones.
module ClosedKeys {
    function root(friend as Friend) as ByteArray {
        return Keys.derive(friend.serverRoot, 0x14);
    }

    function box(friend as Friend) as ClosedBox {
        var room = Keys.toHex(Keys.derive(friend.serverRoot, 0x15).slice(0, 16));
        return new ClosedBox(friend.id, friend.name, friend.isPaused, room, root(friend));
    }
}

//! Says what sharing while closed means, before it is switched on
class ClosedInfoView extends WatchUi.View {
    private var _hasServer as Boolean;

    function initialize(hasServer as Boolean) {
        View.initialize();
        _hasServer = hasServer;
    }

    function onUpdate(dc as Dc) as Void {
        Screen.clear(dc);
        var cx = dc.getWidth() / 2;
        Pixel.write(dc, cx, Screen.px(dc, 56), Screen.px(dc, 230), Screen.px(dc, 3), Texts.get(Rez.Strings.AlsoClosed), Palette.BRIGHT);
        var text = Texts.get(_hasServer ? Rez.Strings.ClosedInfo : Rez.Strings.ClosedNoServer);
        Pixel.paragraph(dc, cx, Screen.px(dc, 84), Graphics.FONT_XTINY, Screen.px(dc, 316), text, Palette.LIGHT);
        Pixel.write(dc, cx, Screen.px(dc, 340), Screen.px(dc, 240), Screen.px(dc, 3), Texts.get(_hasServer ? Rez.Strings.TapToSwitchOn : Rez.Strings.TapToClose), Palette.BRIGHT);
    }
}

class ClosedInfoDelegate extends WatchUi.BehaviorDelegate {
    private var _hasServer as Boolean;
    private var _model as HeartModel;
    private var _item as PixelItem;

    function initialize(hasServer as Boolean, model as HeartModel, item as PixelItem) {
        BehaviorDelegate.initialize();
        _hasServer = hasServer;
        _model = model;
        _item = item;
    }

    //! Tap or start button. Going back changes nothing.
    function onSelect() as Boolean {
        if (_hasServer) {
            _model.setClosed(true);
            _item.value = Menus.describeClosed();
        }
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
