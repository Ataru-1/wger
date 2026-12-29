import Toybox.Cryptography;
import Toybox.Lang;

//! What fits into one direct packet: 24 bits, of which the first 2 are the kind
module DirectMessage {
    const STATUS = 0; // my rate (0 = none) and the id of the friend's last tap I played (0 = none)
    const TAP = 1;    // the rate to play and the id of the tap
    const NAME = 2;   // two bytes of my name and their place

    const MAX_TAP_ID = 0x3FFF;

    function pack(kind as Number, rate as Number, id as Number) as Number {
        return (kind << 22) | (rate << 14) | id;
    }

    function packName(index as Number, first as Number, second as Number) as Number {
        return (NAME << 22) | (index << 16) | (first << 8) | second;
    }

    function kindOf(message as Number) as Number {
        return (message >> 22) & 3;
    }

    function rateOf(message as Number) as Number {
        return (message >> 14) & 0xFF;
    }

    function idOf(message as Number) as Number {
        return message & MAX_TAP_ID;
    }
}

//! Keys. Everything is SHA-256 over fixed length parts with a label byte per purpose.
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

    //! The ANT device number both watches use. Never 0, which means "any".
    function channelNumber(root as ByteArray) as Number {
        var hash = derive(root, 1);
        var number = ((hash[0] & 0xFF) << 8) | (hash[1] & 0xFF);
        return number == 0 ? 1 : number;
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

    //! Text from outside: null unless it is exactly size bytes in small hex letters
    function parseHex(text as String, size as Number) as ByteArray? {
        if (text.length() != 2 * size) {
            return null;
        }
        var chars = text.toUtf8Array();
        for (var i = 0; i < chars.size(); i++) {
            var char = chars[i];
            if (!((char >= 48 && char <= 57) || (char >= 97 && char <= 102))) {
                return null;
            }
        }
        return fromHex(text);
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

//! Turns messages into 8 byte radio packets and back.
//!
//! Hello packet: 0x80, then 7 random bytes (the salt of this app start).
//! Data packet:  15 bit counter, 3 bytes encrypted message, 3 bytes check tag.
//!
//! The key of a data packet depends on the friend secret and on both salts. So a packet recorded
//! earlier is worthless once either watch has restarted, and the counter covers the time between.
class DirectSession {
    private const HELLO = 0x80;
    private const MAX_COUNTER = 0x7FFF;
    private const MAX_RETIRED = 16;

    private var _root as ByteArray;
    private var _salt as ByteArray;
    private var _counter as Number = 0;
    private var _peer as DirectPeer? = null;      // has sent a valid data packet
    private var _candidate as DirectPeer? = null; // only a hello so far, which anybody could send
    private var _retired as Array<ByteArray> = [] as Array<ByteArray>;

    function initialize(root as ByteArray, salt as ByteArray) {
        _root = root;
        _salt = salt;
    }

    //! Time for a new salt. A counter must never be used twice with the same key.
    function isUsedUp() as Boolean {
        return _counter > MAX_COUNTER || _retired.size() >= MAX_RETIRED;
    }

    //! Continue with a new salt. The friend picks it up from the next hello.
    function renew(salt as ByteArray) as Void {
        _salt = salt;
        _counter = 0;
        _candidate = null;
        _retired = [] as Array<ByteArray>;
        var peer = _peer;
        if (peer != null) {
            var renewed = new DirectPeer(_root, _salt, peer.salt);
            renewed.last = peer.last;
            _peer = renewed;
        }
    }

    function hello() as Array<Number> {
        var packet = [HELLO] as Array<Number>;
        for (var i = 0; i < _salt.size(); i++) {
            packet.add(_salt[i] & 0xFF);
        }
        return packet;
    }

    //! Encrypt a 24 bit message. Null while we have not heard the friend's hello.
    function seal(message as Number) as Array<Number>? {
        var peer = _peer != null ? _peer : _candidate;
        if (peer == null || isUsedUp()) {
            return null;
        }
        var counter = _counter;
        _counter++;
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
        if (Keys.isSame(salt, _salt)
            || (peer != null && Keys.isSame(salt, peer.salt))
            || (candidate != null && Keys.isSame(salt, candidate.salt))) {
            return;
        }
        for (var i = 0; i < _retired.size(); i++) {
            if (Keys.isSame(salt, _retired[i])) {
                return;
            }
        }
        _candidate = new DirectPeer(_root, _salt, salt);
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
