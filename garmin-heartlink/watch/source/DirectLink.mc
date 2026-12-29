import Toybox.Cryptography;
import Toybox.Lang;

//! Listens to one friend. For another friend a new one is made, so late packets cannot go astray.
class Listener {
    private const LISTEN_MS = 2500; // once heard: long enough for the salt, the rate and a tap
    private const SEARCH_MS = 8000;

    var link as FriendLink;
    var channel as RadioChannel;
    private var _since as Number;
    private var _heardAt as Number? = null;

    //! Throws if no channel is free
    function initialize(friend as FriendLink, deviceType as Number, now as Number) {
        link = friend;
        _since = now;
        channel = new RadioChannel(friend.friend.number, deviceType, 0, method(:onPacket)); // 0 = any transmission type
    }

    function onPacket(packet as Array<Number>) as Void {
        link.onPacket(packet);
        if (_heardAt == null) {
            _heardAt = link.heardAt;
        }
    }

    //! Somebody else may have a turn
    function isDone(now as Number) as Boolean {
        var at = _heardAt;
        return at != null && at - _since >= 0 ? now - at > LISTEN_MS : now - _since > SEARCH_MS;
    }
}

//! Watch to watch over ANT, without phone or server.
//!
//! Each watch transmits on one channel, always the same, and all its friends listen to it. The
//! packets take turns: 8 places, one per friend, empty ones filled with random bytes. So a friend
//! hears every packet but can read only the own ones, and cannot see how many others there are.
//!
//! To listen, a watch needs one channel per friend. It uses up to 3: one stays with the friend I
//! view, the others go round.
class DirectLink {
    private const DEVICE_TYPE = 72;
    private const MAX_LISTENERS = 3;
    private const SEND_MS = 250;
    private const QUIET_MS = 45000; // longer than the search timeout

    //! How often in a row the radio could not be started
    var failures as Number = 0;
    var sender as DirectSender;

    private var _myNumber as Number;
    private var _transmitter as RadioChannel? = null;
    private var _listeners as Array<Listener?> = [null, null, null] as Array<Listener?>;
    private var _refused as Array<Number> = [0, 0, 0] as Array<Number>; // how often in a row
    private var _listenAt as Array<Number>;
    private var _startAt as Number;
    private var _sendAt as Number;
    private var _restartAt as Number;
    private var _restarts as Number = 0;
    private var _quietSince as Number;
    private var _slot as Number = 0;
    private var _turn as Number;
    private var _urgent as Number = 0;
    private var _isOthersTurn as Boolean = false;

    function initialize(myNumber as Number, now as Number) {
        _myNumber = myNumber;
        sender = new DirectSender(Cryptography.randomBytes(Keys.SALT_SIZE));
        _turn = Cryptography.randomBytes(1)[0] & 7;
        _startAt = now;
        _sendAt = now;
        _restartAt = now;
        _quietSince = now;
        _listenAt = [now, now, now] as Array<Number>;
    }

    //! Call often. friends: all of them. viewed: the one who always has a listener.
    function tick(now as Number, friends as Array<FriendLink>, viewed as FriendLink?, myRate as Number?, myPace as Number?, myName as Array<Number>) as Void {
        try {
            var transmitter = _transmitter;
            if (transmitter == null) {
                if (now - _startAt < 0) {
                    return;
                }
                transmitter = start(now);
            }
            if (!transmitter.keepOpen(now) || !tuneIn(now, friends, viewed)) {
                restart(now);
                return;
            }
            avoidCollision(now, friends, transmitter);
            if (_transmitter != null && now - _sendAt >= 0) {
                _sendAt = now + SEND_MS;
                transmitter.sendPacket(nextPacket(now, friends, myRate, myPace, myName));
            }
        } catch (e) {
            fail(now);
        }
    }

    private function start(now as Number) as RadioChannel {
        // The high half is random, 1 is "independent channel"
        var transmissionType = ((Cryptography.randomBytes(1)[0] & 0x0F) << 4) | 0x11;
        var transmitter = new RadioChannel(_myNumber, DEVICE_TYPE, transmissionType, null);
        _transmitter = transmitter;
        _restartAt = now + randomWait();
        _quietSince = now;
        _listenAt = [now, now, now] as Array<Number>;
        _refused = [0, 0, 0] as Array<Number>;
        return transmitter;
    }

    private function restart(now as Number) as Void {
        stop();
        _startAt = now + 1000;
    }

    //! No free channel, or no ANT for apps on this watch. Try again later.
    private function fail(now as Number) as Void {
        stop();
        failures++;
        _startAt = now + (failures < 6 ? failures * 5000 : 30000);
    }

    //! Give all channels back
    function stop() as Void {
        var transmitter = _transmitter;
        _transmitter = null;
        if (transmitter != null) {
            transmitter.release();
        }
        for (var i = 0; i < MAX_LISTENERS; i++) {
            release(i);
        }
    }

    //! Two watches that transmit at the same instant are deaf to each other. Start again at a random
    //! time while a friend is missing, less often if that would disturb others.
    private function avoidCollision(now as Number, friends as Array<FriendLink>, transmitter as RadioChannel) as Void {
        var heard = 0;
        for (var i = 0; i < friends.size(); i++) {
            if (friends[i].isDirect(now)) {
                heard++;
            }
        }
        if (heard > 0) {
            _quietSince = now;
        }
        if (now - _restartAt >= 0) {
            _restartAt = now + randomWait();
            _restarts++;
            var isQuiet = now - _quietSince > 10000; // not only a few lost packets
            if (isQuiet || (heard > 0 && heard < friends.size() && _restarts % 4 == 0)) {
                transmitter.restart(now);
            }
        }
        if (now - _quietSince > QUIET_MS) {
            restart(now);
        }
    }

    //! 12 to 25 seconds
    private function randomWait() as Number {
        return 12000 + (Cryptography.randomBytes(1)[0] & 0xFF) * 50;
    }

    // --- Who to listen to ---

    //! Returns false if a channel hangs
    private function tuneIn(now as Number, friends as Array<FriendLink>, viewed as FriendLink?) as Boolean {
        // With a single channel the viewed friend has to share it
        var isAlone = _refused[1] >= 3 && _refused[2] >= 3;
        for (var i = 0; i < MAX_LISTENERS; i++) {
            var listener = _listeners[i];
            if (listener == null) {
                var next = now - _listenAt[i] >= 0 ? nextFriend(friends, viewed, isAlone) : null;
                if (next != null) {
                    listen(i, next, now);
                }
                continue;
            }
            var mustGo = !contains(friends, listener.link);
            if (isAlone || !isImportant(listener.link, viewed)) {
                mustGo = mustGo || (listener.isDone(now) && isWaiting(friends, viewed, false))
                    || (!isAlone && !hasGap() && isWaiting(friends, viewed, true));
            }
            if (mustGo) {
                release(i);
                _listenAt[i] = now + 100; // the watch may need a moment to free the channel
            } else if (!listener.channel.keepOpen(now)) {
                return false;
            }
        }
        return true;
    }

    //! A listener is about to become free anyway
    private function hasGap() as Boolean {
        for (var i = 0; i < MAX_LISTENERS; i++) {
            if (_listeners[i] == null && _refused[i] < 3) {
                return true;
            }
        }
        return false;
    }

    private function listen(place as Number, link as FriendLink, now as Number) as Void {
        try {
            link.listenedAt = now;
            _listeners[place] = new Listener(link, DEVICE_TYPE, now);
            _refused[place] = 0;
            failures = 0;
        } catch (e) {
            // This watch gives us fewer channels
            _refused[place]++;
            _listenAt[place] = now + (_refused[place] < 3 ? 1000 : 60000);
            if (_refused[0] >= 3 && _refused[1] >= 3 && _refused[2] >= 3) {
                failures = 3;
            }
        }
    }

    private function release(place as Number) as Void {
        var listener = _listeners[place];
        _listeners[place] = null;
        if (listener != null) {
            listener.channel.release();
        }
    }

    //! The friend I view, and whoever has to confirm a tap of mine
    private function isImportant(link as FriendLink, viewed as FriendLink?) as Boolean {
        return link.isTapWaiting() || (viewed != null && link.friend.id.equals(viewed.friend.id));
    }

    //! Somebody has no listener
    private function isWaiting(friends as Array<FriendLink>, viewed as FriendLink?, onlyImportant as Boolean) as Boolean {
        for (var i = 0; i < friends.size(); i++) {
            if (isFree(friends[i]) && (!onlyImportant || isImportant(friends[i], viewed))) {
                return true;
            }
        }
        return false;
    }

    //! Who gets the next listener: the important ones, then whoever has waited longest. isAlone:
    //! these two take turns.
    private function nextFriend(friends as Array<FriendLink>, viewed as FriendLink?, isAlone as Boolean) as FriendLink? {
        var important = longestWaiting(friends, viewed, true);
        var other = longestWaiting(friends, viewed, false);
        _isOthersTurn = !_isOthersTurn;
        if (important == null || (other != null && isAlone && _isOthersTurn)) {
            return other;
        }
        return important;
    }

    private function longestWaiting(friends as Array<FriendLink>, viewed as FriendLink?, important as Boolean) as FriendLink? {
        var best = null as FriendLink?;
        for (var i = 0; i < friends.size(); i++) {
            var link = friends[i];
            if (isFree(link) && isImportant(link, viewed) == important
                && (best == null || link.listenedAt - best.listenedAt < 0)) {
                best = link;
            }
        }
        return best;
    }

    private function isFree(link as FriendLink) as Boolean {
        if (link.friend.number == 0) {
            return false; // not known yet where it transmits
        }
        for (var i = 0; i < MAX_LISTENERS; i++) {
            var listener = _listeners[i];
            if (listener != null && listener.link.friend.id.equals(link.friend.id)) {
                return false;
            }
        }
        return true;
    }

    private function contains(friends as Array<FriendLink>, link as FriendLink) as Boolean {
        for (var i = 0; i < friends.size(); i++) {
            if (friends[i].friend.id.equals(link.friend.id)) {
                return true;
            }
        }
        return false;
    }

    // --- What to send ---

    //! Of 8 packets 1 is a hello, 3 are for what is urgent, if anything is, and the rest go round
    private function nextPacket(now as Number, friends as Array<FriendLink>, myRate as Number?, myPace as Number?, myName as Array<Number>) as Array<Number> {
        renewSalt(friends);
        var slot = _slot;
        _slot = (slot + 1) % 8;
        if (slot == 0) {
            return sender.hello();
        }
        var link = slot % 2 == 0 ? nextUrgent(now, friends) : null;
        var isUrgent = link != null;
        if (link == null) {
            _turn = (_turn + 1) % Friends.MAX;
            if (_turn < friends.size()) {
                link = friends[_turn];
            }
        }
        var packet = link != null ? link.direct.seal(link.nextMessage(myRate, myPace, myName, isUrgent)) : null;
        return packet != null ? packet : sender.filler();
    }

    private function nextUrgent(now as Number, friends as Array<FriendLink>) as FriendLink? {
        for (var i = 0; i < friends.size(); i++) {
            _urgent = (_urgent + 1) % friends.size();
            if (friends[_urgent].isUrgent(now)) {
                return friends[_urgent];
            }
        }
        return null;
    }

    //! A counter must never be used twice with the same key
    private function renewSalt(friends as Array<FriendLink>) as Void {
        var isNeeded = sender.isUsedUp();
        for (var i = 0; i < friends.size(); i++) {
            isNeeded = isNeeded || friends[i].direct.needsNewSalt();
        }
        if (isNeeded) {
            sender.salt = Cryptography.randomBytes(Keys.SALT_SIZE);
            sender.counter = 0;
            for (var i = 0; i < friends.size(); i++) {
                friends[i].direct.renew();
            }
        }
    }
}
