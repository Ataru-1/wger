import Toybox.Application;
import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.System;

//! How a friend's data reaches us now
module Route {
    const NONE = 0;
    const DIRECT = 1;
    const PHONE = 2;
}

//! A pulse that a friend has sent
class Pulse {
    var from as FriendLink;
    var hr as Number;
    var beats as Array<Number>; // ms, may be empty

    function initialize(friend as FriendLink, rate as Number, intervals as Array<Number>) {
        from = friend;
        hr = rate;
        beats = intervals;
    }
}

//! Everything about one friend: what came last, by which way, and the taps in both directions.
//! The radio (DirectLink) and the server (ServerLink) both deliver here.
class FriendLink {
    private const STALE_MS = 15000;
    private const ACTIVE_MS = 8000;
    private const NEAR_MS = 25000;
    private const TAP_GIVE_UP_MS = 35000;
    private const DIRECT_TAP_MS = 4000;
    private const ACK_MS = 3000;
    private const RADIO_NAME_PARTS = 8;
    private const MAIL_NAME_SIZE = 48;

    var friend as Friend;
    var direct as DirectSession;
    var server as ServerSession;
    var closed as ClosedBox;

    var route as Number = Route.NONE;
    //! False until we have heard of the friend
    var isKnown as Boolean = false;
    //! Two other watches use this friendship on the server
    var isRoomFull as Boolean = false;
    //! When the radio last brought something genuine
    var heardAt as Number? = null;
    //! When a channel was last tuned to this friend. DirectLink keeps it.
    var listenedAt as Number;

    //! For Link to pick up
    var notice as String? = null;
    var pulse as Pulse? = null;

    private var _hr as Number? = null;
    private var _at as Number = 0;
    private var _pace as Number? = null;
    private var _paceAt as Number = 0;

    private var _tapId as Number;
    private var _tapRate as Number = 0;
    private var _tapBeats as Array<Number>? = null; // null: no tap is waiting for the friend
    private var _tapAt as Number = 0;
    private var _mailedTap as Number = 0;
    private var _isSentShown as Boolean = false;

    private var _ackId as Number = 0; // the last tap I got
    private var _ackUntil as Number? = null;

    private var _turn as Number = 0;
    private var _mailCount as Number = 0;
    private var _radioName as NameReader = new NameReader();
    private var _mailName as NameReader = new NameReader();

    function initialize(person as Friend, sender as DirectSender, myId as String) {
        friend = person;
        listenedAt = System.getTimer() - 1;
        direct = new DirectSession(person.root, sender);
        server = new ServerSession(person.serverRoot, myId);
        closed = ClosedKeys.box(person);
        // Go on counting after a restart: the friend ignores an id it has already played
        var last = Application.Storage.getValue(Friends.tapKey(person.id));
        _tapId = last instanceof Number ? last : (Cryptography.randomBytes(1)[0] & 0x7F) + 1;
    }

    //! The radio brings the friend's data now
    function isDirect(now as Number) as Boolean {
        var at = heardAt;
        return at != null && now - at < ACTIVE_MS;
    }

    //! In radio range, though we may be listening to somebody else at the moment
    function isNear(now as Number) as Boolean {
        var at = heardAt;
        return at != null && now - at < NEAR_MS;
    }

    function isStale(now as Number) as Boolean {
        return !isKnown || now - _at > STALE_MS;
    }

    //! The friend's rate, or null when there is none newer than 15 seconds. Never a guess.
    function getRate() as Number? {
        return isStale(System.getTimer()) ? null : _hr;
    }

    //! The friend's pace in a run, by the same rule
    function getPace() as Number? {
        var now = System.getTimer();
        return isStale(now) || now - _paceAt > STALE_MS ? null : _pace;
    }

    function isTapWaiting() as Boolean {
        return _tapBeats != null;
    }

    //! Returns true when the friend has just left radio range
    function tick(now as Number) as Boolean {
        if (_tapBeats != null && now - _tapAt > TAP_GIVE_UP_MS) {
            giveUpTap(Texts.get(Rez.Strings.NotSent));
        }
        var hasLeft = false;
        if (isDirect(now)) {
            route = Route.DIRECT;
        } else if (route == Route.DIRECT) {
            route = Route.NONE;
            hasLeft = true;
        }
        if (isStale(now)) {
            route = Route.NONE;
        }
        return hasLeft;
    }

    function sendTap(hr as Number, beats as Array<Number>, now as Number) as Void {
        _tapId = _tapId % DirectMessage.MAX_TAP_ID + 1;
        Application.Storage.setValue(Friends.tapKey(friend.id), _tapId);
        _tapRate = hr;
        _tapBeats = beats;
        _tapAt = now;
        _isSentShown = false;
        notice = Texts.get(Rez.Strings.Sending);
    }

    //! Stop trying, for example because sharing was paused
    function dropTap() as Void {
        _tapBeats = null;
        if (closed.tapId != 0) {
            closed.tapId = 0;
            closed.save();
        }
    }

    private function finishTap(text as String) as Void {
        _tapBeats = null;
        notice = text;
    }

    private function giveUpTap(text as String) as Void {
        if (isClosedOn()) {
            leaveTap();
        } else {
            finishTap(text);
        }
    }

    // --- The friend's app is closed ---

    //! The friend shares also when closed, and has done so lately
    function isClosedOn() as Boolean {
        return closed.isOn && Closed.isRecent(closed.sentAt, Closed.clock());
    }

    //! Age in minutes of the pulse in closed.rate, or null: the friend is live, or it is too old
    function getClosedAge() as Number? {
        var clock = Closed.clock();
        if (closed.rate == 0 || !isStale(System.getTimer()) || !Closed.isRecent(closed.rateAt, clock)) {
            return null;
        }
        var minutes = (clock - closed.rateAt + 30) / 60;
        return minutes < 1 ? 1 : minutes;
    }

    //! The tap waits on the server for the friend's next look
    function leaveTap() as Void {
        closed.load();
        closed.tapId = _tapId;
        closed.tapRate = _tapRate;
        closed.tapAt = Closed.clock();
        closed.save();
        finishTap(Texts.get(Rez.Strings.TapWaits));
    }

    function onClosedMail(answer as Object?, myId as String) as Void {
        var clock = Closed.clock();
        var news = closed.read(answer, myId, clock);
        if (news == null) {
            return;
        }
        var waited = closed.tapId;
        closed.accept(news, clock);
        if (waited != 0 && closed.tapId == 0) {
            notice = Texts.got(friend.name);
            TapStats.add(friend.statsId(), TapStats.DELIVERED);
        }
        checkClosed();
    }

    //! Play what came while the app was closed, and give up a tap that nobody has taken
    function checkClosed() as Void {
        closed.load();
        var clock = Closed.clock();
        if (closed.missedRate != 0) {
            if (Closed.isRecent(closed.missedAt, clock)) {
                pulse = new Pulse(self, closed.missedRate, [] as Array<Number>);
            }
            closed.missedRate = 0;
            closed.save();
        }
        if (closed.tapId != 0 && !Closed.isRecent(closed.tapAt, clock)) {
            closed.tapId = 0;
            closed.save();
            notice = Texts.get(Rez.Strings.NotSent);
        }
    }

    private function readAck(id as Number) as Void {
        if (_tapBeats != null && id == _tapId) {
            finishTap(Texts.felt(friend.name));
            TapStats.add(friend.statsId(), TapStats.DELIVERED);
        }
    }

    //! The same tap may arrive by both routes, and several times. Play each id once.
    private function receiveTap(id as Number, hr as Number, beats as Array<Number>, now as Number) as Void {
        _ackId = id;
        _ackUntil = now + ACK_MS;
        if (!closed.markPlayed(id)) {
            return;
        }
        if (Rate.valid(hr) != null) {
            pulse = new Pulse(self, hr, beats);
        }
    }

    private function learnName(name as String?) as Void {
        if (name != null && !name.equals(friend.name)) {
            friend.name = name;
            Friends.update(friend);
        }
    }

    // --- Radio ---

    //! Something that cannot wait for the friend's next turn
    function isUrgent(now as Number) as Boolean {
        var until = _ackUntil;
        return _tapBeats != null || (until != null && now - until < 0);
    }

    //! The next 24 bits for this friend
    function nextMessage(myRate as Number?, myPace as Number?, myName as Array<Number>, urgent as Boolean) as Number {
        var turn = _turn;
        _turn = (turn + 1) % 3360; // divides by 4, then by every number of name parts
        if (_tapBeats != null && turn % 2 == 0) {
            return DirectMessage.pack(DirectMessage.TAP, _tapRate, _tapId);
        }
        if (!urgent && turn % 4 == 3) {
            var count = (myName.size() + 1) / 2;
            count = count < 1 ? 1 : (count > RADIO_NAME_PARTS ? RADIO_NAME_PARTS : count);
            var index = (turn / 4) % count;
            return DirectMessage.packName(index, count, byteAt(myName, 2 * index), byteAt(myName, 2 * index + 1));
        }
        if (!urgent) {
            return DirectMessage.pack(DirectMessage.LIVE, shared(myRate), Pace.toCode(friend.isPaused ? null : myPace));
        }
        return DirectMessage.pack(DirectMessage.STATUS, shared(myRate), _ackId);
    }

    private function byteAt(bytes as Array<Number>, index as Number) as Number {
        return index < bytes.size() ? bytes[index] & 0xFF : 0;
    }

    //! To a friend with sharing paused it looks as if the sensor had no reading
    private function shared(myRate as Number?) as Number {
        return myRate == null || friend.isPaused ? 0 : myRate;
    }

    function onPacket(packet as Array<Number>) as Void {
        var message = direct.open(packet);
        if (message == null || !DirectMessage.isValid(message)) {
            return;
        }
        var now = System.getTimer();
        heardAt = now;
        var kind = DirectMessage.kindOf(message);
        if (kind == DirectMessage.STATUS || kind == DirectMessage.LIVE) {
            isKnown = true;
            _hr = Rate.valid(DirectMessage.rateOf(message));
            _at = now;
            if (kind == DirectMessage.LIVE) {
                _pace = Pace.fromCode(DirectMessage.idOf(message));
                _paceAt = now;
            } else {
                readAck(DirectMessage.idOf(message));
            }
        } else if (kind == DirectMessage.TAP) {
            receiveTap(DirectMessage.idOf(message), DirectMessage.rateOf(message), [] as Array<Number>, now);
        } else {
            learnName(_radioName.read((message >> 19) & 7, ((message >> 16) & 7) + 1,
                [(message >> 8) & 0xFF, message & 0xFF] as Array<Number>));
        }
    }

    // --- Server ---

    function makeMail(myRate as Number?, myPace as Number?, myName as Array<Number>, myNumber as Number, now as Number) as String {
        var mail = new Mail();
        mail.rate = shared(myRate);
        mail.pace = Pace.toCode(friend.isPaused ? null : myPace);
        mail.ackId = _ackId;
        mail.number = myNumber;
        var beats = _tapBeats;
        _mailedTap = 0;
        // Near each other the radio delivers the tap. If that takes long, use both ways.
        if (beats != null && !(isDirect(now) && now - _tapAt < DIRECT_TAP_MS)) {
            _mailedTap = _tapId;
            mail.tapId = _tapId;
            mail.tapRate = _tapRate;
            for (var i = 0; i < beats.size() && i < Envelope.EXTRA_SIZE; i++) {
                mail.extra.add(beats[i] > 2550 ? 255 : (beats[i] + 5) / 10);
            }
        } else {
            var size = myName.size() > MAIL_NAME_SIZE ? MAIL_NAME_SIZE : myName.size();
            var count = size == 0 ? 1 : (size + Envelope.EXTRA_SIZE - 1) / Envelope.EXTRA_SIZE;
            var index = _mailCount % count;
            _mailCount = (_mailCount + 1) % 12;
            mail.namePart = index;
            mail.nameParts = count;
            for (var i = index * Envelope.EXTRA_SIZE; i < size && i < (index + 1) * Envelope.EXTRA_SIZE; i++) {
                mail.extra.add(myName[i] & 0xFF);
            }
        }
        return server.seal(mail, now);
    }

    //! Nobody was there
    function onNoMail(now as Number) as Void {
        if (isStale(now)) {
            isKnown = false;
        }
        if (isTapMailed() && !isNear(now)) { // else the radio may still deliver it
            giveUpTap(Texts.get(Rez.Strings.NoFriend));
        }
    }

    private function isTapMailed() as Boolean {
        return _tapBeats != null && _mailedTap == _tapId;
    }

    //! senderId and age (seconds) are what the server says
    function onMail(senderId as String, age as Number, blob as String, now as Number) as Void {
        if (isTapMailed() && !_isSentShown) {
            _isSentShown = true;
            notice = Texts.get(Rez.Strings.Sent);
        }
        var mail = server.open(senderId, blob, now);
        if (mail == null) {
            return; // the same as before, or not genuine: what we have gets old and disappears
        }
        readAck(mail.ackId);
        if (mail.tapId != 0) {
            var beats = [] as Array<Number>;
            for (var i = 0; mail.nameParts == 0 && i < mail.extra.size(); i++) {
                if (mail.extra[i] >= 24 && mail.extra[i] <= 240) {
                    beats.add(mail.extra[i] * 10);
                }
            }
            receiveTap(mail.tapId, mail.tapRate, beats, now);
        } else if (mail.namePart < mail.nameParts) {
            learnName(_mailName.read(mail.namePart, mail.nameParts, mail.extra));
        }
        if (mail.number != 0 && mail.number != friend.number) {
            friend.number = mail.number;
            Friends.update(friend);
        }
        var at = now - (age < STALE_MS / 1000 ? age * 1000 : STALE_MS);
        if (isDirect(now) || (isKnown && at - _at < 0)) {
            return; // the radio is quicker
        }
        _hr = Rate.valid(mail.rate);
        _at = at;
        _pace = Pace.fromCode(mail.pace);
        _paceAt = at;
        isKnown = true;
        if (!isStale(now)) {
            route = Route.PHONE;
        }
    }
}
