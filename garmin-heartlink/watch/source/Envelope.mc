import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.StringUtil;

//! Everything one watch tells the other through the server. 0 or "" where there is nothing.
(:background)
class Mail {
    var salt as ByteArray = new [8]b;     // new at each start of the sender
    var counter as Number = 0;            // goes up with each message
    var echoSalt as ByteArray = new [8]b; // salt and counter of the last message the sender got
    var echoCounter as Number = 0;
    var rate as Number = 0;
    var pace as Number = 0;               // only in a run, see Pace
    var tapId as Number = 0;
    var tapRate as Number = 0;
    var ackId as Number = 0;              // the last tap the sender has received
    var number as Number = 0;             // where the sender transmits by radio
    var namePart as Number = 0;           // which part of the name is in extra, if there is no tap
    var nameParts as Number = 0;          // 0: extra holds the beats before the tap, in 10 ms
    var extra as Array<Number> = [] as Array<Number>;

    function initialize() {
    }
}

//! The two keys for what one watch sends. The sender's id is part of them, so a message that comes
//! back to its sender, or under another id, does not open.
(:background)
class EnvelopeKeys {
    var encryption as ByteArray;
    var check as ByteArray;

    function initialize(root as ByteArray, senderId as String) {
        encryption = make(root, 1, senderId).slice(0, 16);
        check = make(root, 2, senderId);
    }

    private function make(root as ByteArray, label as Number, senderId as String) as ByteArray {
        var data = []b;
        data.addAll(root);
        data.add(label);
        data.addAll(Keys.fromText(senderId));
        return Keys.sha256(data);
    }
}

//! Mail to text for the server and back: AES-128-CBC with a random IV, then the first half of
//! HMAC-SHA256 over IV and ciphertext. Always the same size, so the server cannot tell what is in it.
(:background)
module Envelope {
    const IV_SIZE = 16;
    const TEXT_SIZE = 48;
    const TAG_SIZE = 16;
    const EXTRA_SIZE = 14;
    const LENGTH = 108; // as text
    const VERSION = 3;

    function seal(keys as EnvelopeKeys, mail as Mail) as String {
        return sealData(keys, pack(mail));
    }

    //! TEXT_SIZE bytes
    function sealData(keys as EnvelopeKeys, data as ByteArray) as String {
        var iv = Cryptography.randomBytes(IV_SIZE);
        var sealed = []b;
        sealed.addAll(iv);
        sealed.addAll(cipher(keys, iv).encrypt(data));
        sealed.addAll(tag(keys, sealed));
        return toText(sealed);
    }

    //! Null unless the friend has made exactly this text
    function open(keys as EnvelopeKeys, text as String) as Mail? {
        var data = openData(keys, text);
        return data != null ? unpack(data) : null;
    }

    function openData(keys as EnvelopeKeys, text as String) as ByteArray? {
        var data = fromText(text);
        var end = IV_SIZE + TEXT_SIZE;
        if (data == null || data.size() != end + TAG_SIZE
            || !Keys.isSame(tag(keys, data.slice(0, end)), data.slice(end, end + TAG_SIZE))) {
            return null;
        }
        var iv = data.slice(0, IV_SIZE);
        return cipher(keys, iv).decrypt(data.slice(IV_SIZE, end));
    }

    //! Base64 by the watch itself: shorter than hex, and much faster than a loop
    function toText(data as ByteArray) as String {
        return StringUtil.convertEncodedString(data, {
            :fromRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation => StringUtil.REPRESENTATION_STRING_BASE64
        }) as String;
    }

    function fromText(text as String) as ByteArray? {
        if (text.length() != LENGTH) {
            return null;
        }
        try {
            return StringUtil.convertEncodedString(text, {
                :fromRepresentation => StringUtil.REPRESENTATION_STRING_BASE64,
                :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY
            }) as ByteArray;
        } catch (e) {
            return null; // not base64
        }
    }

    function cipher(keys as EnvelopeKeys, iv as ByteArray) as Cryptography.Cipher {
        return new Cryptography.Cipher({
            :algorithm => Cryptography.CIPHER_AES128,
            :mode => Cryptography.MODE_CBC,
            :key => keys.encryption,
            :iv => iv
        });
    }

    function tag(keys as EnvelopeKeys, data as ByteArray) as ByteArray {
        var hmac = new Cryptography.HashBasedMessageAuthenticationCode({
            :algorithm => Cryptography.HASH_SHA256,
            :key => keys.check
        });
        hmac.update(data);
        return hmac.digest().slice(0, TAG_SIZE);
    }

    function pack(mail as Mail) as ByteArray {
        var data = []b;
        data.add(VERSION);
        data.addAll(mail.salt);
        addNumber(data, mail.counter, 4);
        data.addAll(mail.echoSalt);
        addNumber(data, mail.echoCounter, 4);
        addNumber(data, mail.rate, 1);
        addNumber(data, mail.pace, 1);
        addNumber(data, mail.tapId, 1);
        addNumber(data, mail.tapRate, 1);
        addNumber(data, mail.ackId, 2);
        addNumber(data, mail.number, 2);
        data.add((mail.namePart << 4) | mail.nameParts);
        for (var i = 0; i < EXTRA_SIZE; i++) {
            data.add(i < mail.extra.size() ? mail.extra[i] & 0xFF : 0);
        }
        return data;
    }

    function unpack(data as ByteArray) as Mail? {
        if (data[0] != VERSION) {
            return null;
        }
        var mail = new Mail();
        mail.salt = data.slice(1, 9);
        mail.counter = numberAt(data, 9, 4);
        mail.echoSalt = data.slice(13, 21);
        mail.echoCounter = numberAt(data, 21, 4);
        mail.rate = numberAt(data, 25, 1);
        mail.pace = numberAt(data, 26, 1);
        mail.tapId = numberAt(data, 27, 1);
        mail.tapRate = numberAt(data, 28, 1);
        mail.ackId = numberAt(data, 29, 2);
        mail.number = numberAt(data, 31, 2);
        mail.namePart = (data[33] >> 4) & 0x0F;
        mail.nameParts = data[33] & 0x0F;
        for (var i = 34; i < 34 + EXTRA_SIZE; i++) {
            mail.extra.add(data[i] & 0xFF);
        }
        return mail;
    }

    function addNumber(data as ByteArray, value as Number, size as Number) as Void {
        for (var shift = 8 * (size - 1); shift >= 0; shift -= 8) {
            data.add((value >> shift) & 0xFF);
        }
    }

    function numberAt(data as ByteArray, at as Number, size as Number) as Number {
        var value = 0;
        for (var i = 0; i < size; i++) {
            value = (value << 8) | (data[at + i] & 0xFF);
        }
        return value;
    }
}

//! Seals my messages and decides which of the friend's are genuine, new and current.
//!
//! The server is not trusted. Each message repeats the salt and counter of the last one its sender
//! got. If that is a message I have sent since this start, and not long ago, the answer cannot be
//! older than that. So nothing recorded before a restart is ever shown, and the server can hold a
//! message back for a minute at most.
class ServerSession {
    private const MAX_AGE_MS = 60000;
    private const MAX_RETIRED = 16;

    //! The friend does not know my salt yet, or I have just learned theirs: answer soon
    var isMeeting as Boolean = false;

    private var _root as ByteArray;
    private var _myId as String;
    private var _myKeys as EnvelopeKeys;
    private var _friendId as String = "";
    private var _friendKeys as EnvelopeKeys? = null;

    private var _salt as ByteArray;
    private var _counter as Number = 0;
    private var _sent as Array<Array<Number>> = [] as Array<Array<Number>>; // counter and time

    private var _echoSalt as ByteArray = new [8]b; // last genuine message, current or not
    private var _echoCounter as Number = 0;
    private var _lastSalt as ByteArray? = null;    // last current message
    private var _lastCounter as Number = 0;
    private var _retired as Array<ByteArray> = [] as Array<ByteArray>; // earlier starts of the friend

    function initialize(root as ByteArray, myId as String) {
        _root = root;
        _myId = myId;
        _myKeys = new EnvelopeKeys(root, myId);
        _salt = Cryptography.randomBytes(8);
    }

    //! Fills in the parts about the order of messages, and seals
    function seal(mail as Mail, now as Number) as String {
        _counter++;
        while (_sent.size() > 0 && now - _sent[0][1] > MAX_AGE_MS) {
            _sent = _sent.slice(1, null) as Array<Array<Number>>;
        }
        _sent.add([_counter, now] as Array<Number>);
        mail.salt = _salt;
        mail.counter = _counter;
        mail.echoSalt = _echoSalt;
        mail.echoCounter = _echoCounter;
        return Envelope.seal(_myKeys, mail);
    }

    //! Null for everything that is not a new and current message of the friend
    function open(senderId as String, text as String, now as Number) as Mail? {
        isMeeting = false;
        if (senderId.equals(_myId)) {
            return null;
        }
        var keys = _friendKeys;
        if (keys == null || !senderId.equals(_friendId)) {
            keys = new EnvelopeKeys(_root, senderId);
            _friendKeys = keys;
            _friendId = senderId;
        }
        var mail = Envelope.open(keys, text);
        if (mail == null || isRetired(mail.salt)) {
            return null;
        }
        if (!Keys.isSame(mail.salt, _echoSalt)) {
            _echoSalt = mail.salt;
            _echoCounter = mail.counter;
            isMeeting = true;
        } else if (mail.counter > _echoCounter) {
            _echoCounter = mail.counter;
        }
        if (!isCurrent(mail, now)) {
            return null;
        }
        var lastSalt = _lastSalt;
        if (lastSalt != null && Keys.isSame(mail.salt, lastSalt)) {
            if (mail.counter <= _lastCounter) {
                return null; // seen already
            }
        } else if (lastSalt != null) {
            _retired.add(lastSalt);
            if (_retired.size() > MAX_RETIRED) {
                _retired = _retired.slice(1, null) as Array<ByteArray>;
            }
        }
        _lastSalt = mail.salt;
        _lastCounter = mail.counter;
        return mail;
    }

    private function isCurrent(mail as Mail, now as Number) as Boolean {
        if (!Keys.isSame(mail.echoSalt, _salt)) {
            return false;
        }
        for (var i = 0; i < _sent.size(); i++) {
            if (_sent[i][0] == mail.echoCounter) {
                return now - _sent[i][1] <= MAX_AGE_MS;
            }
        }
        return false;
    }

    private function isRetired(salt as ByteArray) as Boolean {
        for (var i = 0; i < _retired.size(); i++) {
            if (Keys.isSame(_retired[i], salt)) {
                return true;
            }
        }
        return false;
    }
}
