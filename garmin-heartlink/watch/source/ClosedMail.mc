import Toybox.Application;
import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.Time;

//! Sharing while the app is closed. Apart from the live link in everything: other keys, other rooms
//! on the server, another kind of message. A live message can never pass for one of these or back.
//!
//! A closed app cannot answer, so the 60 second rule of ServerSession is not possible here. Instead
//! each message has a counter that is kept over restarts, and the time it was made.
(:background)
module Closed {
    const SETTING = "closed";         // 1 = also share when closed
    const ACTIVE = "closedActive";    // the app is closed now, so the background part shares
    const LIST = "closedList";        // what the background part needs to know about the friends
    const URL = "closedUrl";
    const COUNTER = "closedCounter";
    const DEVICE = "deviceId";
    const NOISE = "noise";

    const MAX_AGE = 900;   // seconds until a pulse or a tap is too old
    const MAX_AHEAD = 300; // so much may the friend's clock be ahead
    const BATCH = 4;
    const VERSION = 1;

    function isOn() as Boolean {
        return isSet(SETTING);
    }

    function isSet(key as String) as Boolean {
        var value = Application.Storage.getValue(key);
        return value instanceof Number && value == 1;
    }

    function clock() as Number {
        return Time.now().value();
    }

    //! Made not more than 15 minutes ago
    function isRecent(at as Number, now as Number) as Boolean {
        return now - at <= MAX_AGE && at - now <= MAX_AHEAD;
    }

    //! Counters nobody else gets, first of them returned. Saved before the first is used.
    function reserve(count as Number) as Number {
        var last = Application.Storage.getValue(COUNTER);
        var first = last instanceof Number ? last + 1 : 1;
        Application.Storage.setValue(COUNTER, first + count - 1);
        return first;
    }

    //! Requests hold 2 or 4 messages, like the live ones
    function places(friends as Number) as Number {
        return friends <= 2 ? 2 : (friends <= BATCH ? BATCH : 2 * BATCH);
    }

    //! For an empty place. The room is always the same one, or the server could tell.
    function filler(noise as ByteArray, place as Number) as String {
        var size = Envelope.IV_SIZE + Envelope.TEXT_SIZE + Envelope.TAG_SIZE;
        return Keys.toHex(Keys.derive(noise, 100 + place).slice(0, 16)) + Envelope.toText(Cryptography.randomBytes(size));
    }

    function stateKey(id as String) as String {
        return "closed-" + id;
    }
}

//! What a genuine message says
(:background)
class ClosedNews {
    var sender as String;
    var counter as Number;
    var sentAt as Number;  // seconds since 1970, by the friend's clock
    var isOn as Boolean;   // the friend shares when closed, so taps may wait
    var rate as Number;
    var rateAt as Number;
    var tapId as Number;
    var tapRate as Number;
    var tapAt as Number;
    var ackId as Number;

    function initialize(from as String, data as ByteArray) {
        sender = from;
        counter = Envelope.numberAt(data, 1, 4);
        sentAt = Envelope.numberAt(data, 5, 4);
        isOn = data[9] == 1;
        rate = Envelope.numberAt(data, 10, 1);
        rateAt = Envelope.numberAt(data, 11, 4);
        tapId = Envelope.numberAt(data, 15, 1);
        tapRate = Envelope.numberAt(data, 16, 1);
        tapAt = Envelope.numberAt(data, 17, 4);
        ackId = Envelope.numberAt(data, 21, 1);
    }
}

//! One friend: keys, and what both sides know. The state is in the storage, because the open app and
//! the background part take turns with it.
(:background)
class ClosedBox {
    var id as String;
    var name as String;
    var isPaused as Boolean;
    var room as String;
    private var _root as ByteArray;

    // Last genuine message of the friend
    var sender as String = "";
    var counter as Number = 0;
    var sentAt as Number = 0;
    var isOn as Boolean = false;
    var rate as Number = 0;
    var rateAt as Number = 0;
    // Taps of the friend: the last ones I got, live or not, and the one that has not been felt yet
    var played as Array<Number> = [] as Array<Number>;
    var ackId as Number = 0;
    var missedRate as Number = 0;
    var missedAt as Number = 0;
    // My tap that waits for the friend
    var tapId as Number = 0;
    var tapRate as Number = 0;
    var tapAt as Number = 0;

    function initialize(friendId as String, friendName as String, paused as Boolean, serverRoom as String, root as ByteArray) {
        id = friendId;
        name = friendName;
        isPaused = paused;
        room = serverRoom;
        _root = root;
        load();
    }

    function load() as Void {
        var stored = Application.Storage.getValue(Closed.stateKey(id));
        if (stored instanceof Array) {
            sender = stored[0] as String;
            counter = stored[1] as Number;
            sentAt = stored[2] as Number;
            isOn = stored[3] as Boolean;
            rate = stored[4] as Number;
            rateAt = stored[5] as Number;
            played = stored[6] as Array<Number>;
            ackId = stored[7] as Number;
            missedRate = stored[8] as Number;
            missedAt = stored[9] as Number;
            tapId = stored[10] as Number;
            tapRate = stored[11] as Number;
            tapAt = stored[12] as Number;
        }
    }

    function save() as Void {
        Application.Storage.setValue(Closed.stateKey(id), [sender, counter, sentAt, isOn, rate, rateAt, played,
            ackId, missedRate, missedAt, tapId, tapRate, tapAt] as Array<Application.PropertyValueType>);
    }

    //! Room and message. Always the same size.
    function seal(myId as String, number as Number, myRate as Number, myRateAt as Number, now as Number) as String {
        var data = []b;
        data.add(Closed.VERSION);
        Envelope.addNumber(data, number, 4);
        Envelope.addNumber(data, now, 4);
        data.add(Closed.isOn() ? 1 : 0);
        // To a paused friend it looks as if the sensor had no reading
        Envelope.addNumber(data, isPaused ? 0 : myRate, 1);
        Envelope.addNumber(data, isPaused ? 0 : myRateAt, 4);
        var hasTap = tapId != 0 && !isPaused && Closed.isRecent(tapAt, now);
        Envelope.addNumber(data, hasTap ? tapId : 0, 1);
        Envelope.addNumber(data, hasTap ? tapRate : 0, 1);
        Envelope.addNumber(data, hasTap ? tapAt : 0, 4);
        Envelope.addNumber(data, ackId, 1);
        while (data.size() < Envelope.TEXT_SIZE) {
            data.add(0);
        }
        return room + Envelope.sealData(new EnvelopeKeys(_root, myId), data);
    }

    //! An answer of the server: 16 characters sender, 2 for the live link only, then the message.
    //! Null unless it is from the friend, new and recent. Nothing is saved yet.
    function read(answer as Object?, myId as String, now as Number) as ClosedNews? {
        if (!(answer instanceof String) || answer.length() != 18 + Envelope.LENGTH) {
            return null;
        }
        var from = answer.substring(0, 16) as String;
        if (from.equals(myId)) {
            return null;
        }
        var data = Envelope.openData(new EnvelopeKeys(_root, from), answer.substring(18, answer.length()) as String);
        if (data == null || data[0] != Closed.VERSION) {
            return null;
        }
        load();
        var news = new ClosedNews(from, data);
        // Another sender: the friend has installed the app again, with the same shared code
        var isNew = from.equals(sender) ? news.counter > counter : news.sentAt > sentAt;
        return isNew && Closed.isRecent(news.sentAt, now) ? news : null;
    }

    function hasNewTap(news as ClosedNews, now as Number) as Boolean {
        return news.tapId != 0 && news.tapRate >= 25 && news.tapRate <= 250
            && Closed.isRecent(news.tapAt, now) && played.indexOf(news.tapId) < 0;
    }

    //! Remember all of it. Only after this may the user see or feel anything.
    function accept(news as ClosedNews, now as Number) as Void {
        sender = news.sender;
        counter = news.counter;
        sentAt = news.sentAt;
        isOn = news.isOn;
        rate = news.rate >= 25 && news.rate <= 250 ? news.rate : 0;
        rateAt = news.rateAt;
        if (hasNewTap(news, now)) {
            missedRate = news.tapRate;
            missedAt = news.tapAt;
            addPlayed(news.tapId);
        }
        if (news.tapId != 0) {
            ackId = news.tapId;
        }
        if (tapId != 0 && news.ackId == tapId) {
            tapId = 0;
        }
        save();
    }

    private function addPlayed(tap as Number) as Void {
        played.add(tap);
        if (played.size() > 8) {
            played = played.slice(1, null) as Array<Number>;
        }
    }

    //! A tap came by the live link. False if I have had it before, also through the background.
    function markPlayed(tap as Number) as Boolean {
        if (played.indexOf(tap) < 0) {
            load();
        }
        if (played.indexOf(tap) >= 0) {
            return false;
        }
        addPlayed(tap);
        save();
        return true;
    }
}
