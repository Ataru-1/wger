import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.StringUtil;

//! What fits into one direct packet: 24 bits, of which the first 2 are the kind
module DirectMessage {
    const STATUS = 0; // urgent: my rate (0 = none) and the id of the friend's last tap I got (0 = none)
    const TAP = 1;    // the rate to play and the id of the tap
    const NAME = 2;   // two bytes of my name, their place and the number of parts
    const LIVE = 3;   // usual: my rate and in a run my pace (0 = none), see Pace

    const MAX_TAP_ID = 255;

    function pack(kind as Number, rate as Number, id as Number) as Number {
        return (kind << 22) | (rate << 14) | (id << 6);
    }

    function packName(index as Number, count as Number, first as Number, second as Number) as Number {
        return (NAME << 22) | (index << 19) | ((count - 1) << 16) | (first << 8) | second;
    }

    //! We hear many packets that are for others. One in 16 million passes the check by chance,
    //! so what does not make sense is refused too.
    function isValid(message as Number) as Boolean {
        var kind = kindOf(message);
        if (kind == NAME) {
            return ((message >> 19) & 7) <= ((message >> 16) & 7);
        }
        if ((message & 0x3F) != 0) {
            return false;
        }
        var hasRate = Rate.valid(rateOf(message)) != null;
        if (kind == TAP) {
            return hasRate && idOf(message) != 0;
        }
        return (hasRate || rateOf(message) == 0)
            && (kind == STATUS || idOf(message) == 0 || Pace.fromCode(idOf(message)) != null);
    }

    function kindOf(message as Number) as Number {
        return (message >> 22) & 3;
    }

    function rateOf(message as Number) as Number {
        return (message >> 14) & 0xFF;
    }

    //! Of a LIVE message this is the pace
    function idOf(message as Number) as Number {
        return (message >> 6) & 0xFF;
    }
}

module Rate {
    //! The value if it can be a heart rate, else null
    function valid(value as Object?) as Number? {
        if (value instanceof Number && value >= 25 && value <= 250) {
            return value;
        }
        return null;
    }
}

//! Pace is seconds for a kilometer in the app, and a multiple of 5 seconds on its way to a friend
module Pace {
    const STEP = 5;

    //! Null if that is no pace of a runner: 1 to 20 minutes
    function fromCode(code as Number) as Number? {
        return code >= 12 && code <= 240 ? code * STEP : null;
    }

    function toCode(seconds as Number?) as Number {
        return seconds == null ? 0 : seconds / STEP;
    }
}

//! Puts a name together from parts that arrive one by one
class NameReader {
    private var _parts as Array<Array<Number>?> = [] as Array<Array<Number>?>;

    //! Returns the name when all parts are there, else null
    function read(index as Number, count as Number, bytes as Array<Number>) as String? {
        if (_parts.size() != count) {
            _parts = new [count] as Array<Array<Number>?>;
        }
        _parts[index] = bytes;
        var all = [] as Array<Number>;
        for (var i = 0; i < count; i++) {
            var part = _parts[i];
            if (part == null) {
                return null;
            }
            for (var k = 0; k < part.size(); k++) {
                if (part[k] != 0) {
                    all.add(part[k]);
                }
            }
        }
        try {
            return all.size() > 0 ? StringUtil.utf8ArrayToString(all) as String : null;
        } catch (e) {
            return null; // parts of an old and a new name. The next round is right.
        }
    }
}

//! Keys. Everything is SHA-256 over fixed length parts with a label byte per purpose.
(:background)
module Keys {
    const SALT_SIZE = 7;

    function sha256(data as ByteArray) as ByteArray {
        var hash = new Cryptography.Hash({ :algorithm => Cryptography.HASH_SHA256 });
        hash.update(data);
        return hash.digest();
    }

    function fromText(text as String) as ByteArray {
        var numbers = text.toUtf8Array();
        var result = []b;
        for (var i = 0; i < numbers.size(); i++) {
            result.add(numbers[i] & 0xFF);
        }
        return result;
    }

    function derive(secret as ByteArray, label as Number) as ByteArray {
        var data = []b;
        data.addAll(secret);
        data.add(label);
        return sha256(data);
    }

    //! The friend secret from the long shared code in the settings
    function fromCode(code as String) as ByteArray {
        return sha256(fromText("HeartLink code 1:" + code));
    }

    //! From the friend secret: the key for the radio. It never leaves the watch.
    function radioRoot(secret as ByteArray) as ByteArray {
        return derive(secret, 0x10);
    }

    //! From the friend secret: the name of our room on the server. Tells nothing about radioRoot.
    function serverRoom(secret as ByteArray) as String {
        return toHex(derive(secret, 0x11).slice(0, 16));
    }

    //! From the friend secret: what the keys for messages through the server are made of. Stays on
    //! the watch. (Label 0x12 is the id in the friend list.)
    function serverRoot(secret as ByteArray) as ByteArray {
        return derive(secret, 0x13);
    }

    //! AES for one direction between two app starts. A salt is new at each start, so is the key.
    function cipher(root as ByteArray, from as ByteArray, to as ByteArray) as Cryptography.Cipher {
        var data = []b;
        data.addAll(root);
        data.add(2);
        data.addAll(from);
        data.addAll(to);
        return new Cryptography.Cipher({
            :algorithm => Cryptography.CIPHER_AES128,
            :mode => Cryptography.MODE_ECB,
            :key => sha256(data).slice(0, 16)
        });
    }

    function isSame(a as ByteArray, b as ByteArray) as Boolean {
        if (a.size() != b.size()) {
            return false;
        }
        for (var i = 0; i < a.size(); i++) {
            if ((a[i] & 0xFF) != (b[i] & 0xFF)) {
                return false;
            }
        }
        return true;
    }

    function toHex(bytes as ByteArray) as String {
        var text = "";
        for (var i = 0; i < bytes.size(); i++) {
            text += (bytes[i] & 0xFF).format("%02x");
        }
        return text;
    }

    function fromHex(text as String) as ByteArray {
        var chars = text.toUtf8Array();
        var result = []b;
        for (var i = 0; i + 1 < chars.size(); i += 2) {
            result.add((hexDigit(chars[i]) << 4) | hexDigit(chars[i + 1]));
        }
        return result;
    }

    function hexDigit(char as Number) as Number {
        return char >= 97 ? char - 87 : char - 48;
    }
}

//! The friend's watch since its last start
class DirectPeer {
    var salt as ByteArray;
    var send as Cryptography.Cipher;
    var receive as Cryptography.Cipher;
    var last as Number = -1; // highest counter accepted so far

    function initialize(root as ByteArray, mine as ByteArray, theirs as ByteArray) {
        salt = theirs;
        send = Keys.cipher(root, mine, theirs);
        receive = Keys.cipher(root, theirs, mine);
    }
}

//! What my packets to all friends have in common: the salt of this app start and one counter.
//! Because of the one counter nobody can tell how many friends a watch sends to.
class DirectSender {
    const MAX_COUNTER = 0x7FFF;

    var salt as ByteArray;
    var counter as Number = 0;

    function initialize(newSalt as ByteArray) {
        salt = newSalt;
    }

    function isUsedUp() as Boolean {
        return counter > MAX_COUNTER;
    }

    function take() as Number {
        counter++;
        return counter - 1;
    }

    //! To everybody
    function hello() as Array<Number> {
        var packet = [0x80] as Array<Number>;
        for (var i = 0; i < salt.size(); i++) {
            packet.add(salt[i] & 0xFF);
        }
        return packet;
    }

    //! For nobody. Looks like a data packet.
    function filler() as Array<Number> {
        var number = take();
        var packet = [number >> 8, number & 0xFF] as Array<Number>;
        var bytes = Cryptography.randomBytes(6);
        for (var i = 0; i < bytes.size(); i++) {
            packet.add(bytes[i] & 0xFF);
        }
        return packet;
    }
}

//! Turns messages for one friend into 8 byte radio packets and back.
//!
//! Hello packet: 0x80, then 7 random bytes (the salt of this app start).
//! Data packet:  15 bit counter, 3 bytes encrypted message, 3 bytes check tag.
//!
//! The key of a data packet depends on the friend secret and on both salts. So a packet recorded
//! earlier is worthless once either watch has restarted, and the counter covers the time between.
//! A watch also hears the packets for others. They do not pass the check.
class DirectSession {
    private const HELLO = 0x80;
    private const MAX_RETIRED = 16;

    private var _root as ByteArray;
    private var _sender as DirectSender;
    private var _peer as DirectPeer? = null;      // has sent a valid data packet
    private var _candidate as DirectPeer? = null; // only a hello so far, which anybody could send
    private var _retired as Array<ByteArray> = [] as Array<ByteArray>;

    function initialize(root as ByteArray, sender as DirectSender) {
        _root = root;
        _sender = sender;
    }

    function needsNewSalt() as Boolean {
        return _retired.size() >= MAX_RETIRED;
    }

    //! The sender has a new salt. The friend picks it up from the next hello.
    function renew() as Void {
        _candidate = null;
        _retired = [] as Array<ByteArray>;
        var peer = _peer;
        if (peer != null) {
            var renewed = new DirectPeer(_root, _sender.salt, peer.salt);
            renewed.last = peer.last;
            _peer = renewed;
        }
    }

    //! Encrypt a 24 bit message. Null while we have not heard the friend's hello.
    function seal(message as Number) as Array<Number>? {
        var peer = _peer != null ? _peer : _candidate;
        if (peer == null || _sender.isUsedUp()) {
            return null;
        }
        var counter = _sender.take();
        var pad = block(peer.send, 1, counter, null);
        var packet = [
            counter >> 8,
            counter & 0xFF,
            ((message >> 16) & 0xFF) ^ (pad[0] & 0xFF),
            ((message >> 8) & 0xFF) ^ (pad[1] & 0xFF),
            (message & 0xFF) ^ (pad[2] & 0xFF)
        ] as Array<Number>;
        var tag = block(peer.send, 2, counter, packet);
        for (var i = 0; i < 3; i++) {
            packet.add(tag[i] & 0xFF);
        }
        return packet;
    }

    //! Read a received packet. Returns a message only if it comes from the friend and is new.
    function open(packet as Array<Number>) as Number? {
        if (packet.size() != 8) {
            return null;
        }
        if (packet[0] >= HELLO) {
            if (packet[0] == HELLO) {
                readHello(packet);
            }
            return null;
        }
        var counter = (packet[0] << 8) | packet[1];
        var peer = _peer;
        if (peer != null && isGenuine(peer, counter, packet)) {
            peer.last = counter;
            return decrypt(peer, counter, packet);
        }
        var candidate = _candidate;
        if (candidate != null && isGenuine(candidate, counter, packet)) {
            // The friend's app has (re)started. Its old packets are not accepted any more.
            if (peer != null) {
                _retired.add(peer.salt);
            }
            candidate.last = counter;
            _peer = candidate;
            _candidate = null;
            return decrypt(candidate, counter, packet);
        }
        return null;
    }

    private function readHello(packet as Array<Number>) as Void {
        var salt = []b;
        for (var i = 1; i < 8; i++) {
            salt.add(packet[i]);
        }
        var peer = _peer;
        var candidate = _candidate;
        if (Keys.isSame(salt, _sender.salt)
            || (peer != null && Keys.isSame(salt, peer.salt))
            || (candidate != null && Keys.isSame(salt, candidate.salt))) {
            return;
        }
        for (var i = 0; i < _retired.size(); i++) {
            if (Keys.isSame(salt, _retired[i])) {
                return;
            }
        }
        _candidate = new DirectPeer(_root, _sender.salt, salt);
    }

    private function isGenuine(peer as DirectPeer, counter as Number, packet as Array<Number>) as Boolean {
        if (counter <= peer.last) {
            return false; // repeated or replayed
        }
        var tag = block(peer.receive, 2, counter, packet);
        for (var i = 0; i < 3; i++) {
            if ((tag[i] & 0xFF) != packet[5 + i]) {
                return false;
            }
        }
        return true;
    }

    private function decrypt(peer as DirectPeer, counter as Number, packet as Array<Number>) as Number {
        var pad = block(peer.receive, 1, counter, null);
        return ((packet[2] ^ (pad[0] & 0xFF)) << 16)
            | ((packet[3] ^ (pad[1] & 0xFF)) << 8)
            | (packet[4] ^ (pad[2] & 0xFF));
    }

    //! One AES block. Use 1 gives the bytes to encrypt with, use 2 the tag over the encrypted bytes.
    private function block(cipher as Cryptography.Cipher, use as Number, counter as Number, packet as Array<Number>?) as ByteArray {
        var input = new [16]b;
        input[0] = use;
        input[1] = counter >> 8;
        input[2] = counter & 0xFF;
        if (packet != null) {
            input[3] = packet[2];
            input[4] = packet[3];
            input[5] = packet[4];
        }
        return cipher.encrypt(input);
    }
}
