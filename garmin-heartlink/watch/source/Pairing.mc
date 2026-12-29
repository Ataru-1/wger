import Toybox.Cryptography;
import Toybox.Lang;

module PairState {
    const TALKING = 0; // exchanging keys
    const CODE = 1;    // code known: show it, or wait for the user to enter it
    const ASK = 2;     // the other watch says the code was right: ask our user
    const DONE = 3;    // secret may be saved
    const FAILED = 4;
}

//! Two watches side by side agree on a new secret and check with a 6 digit code that nobody is
//! in between.
//!
//! 1. The watch that will show the code sends a fingerprint of its public key and a random number.
//! 2. The other one answers with its own public key.
//! 3. Only now the first one sends its key and random number. The other checks the fingerprint.
//! 4. Both get the same ECDH secret, and work out the code from everything sent. The user copies the
//!    code from one watch to the other, and that watch compares it with its own.
//!
//! The code itself is no secret. Somebody who sits between the two watches ends up with two
//! different codes, and because of the fingerprint cannot search for keys that make them equal:
//! there is one try, with a chance of 1 in a million.
class PairExchange {
    private const HERE = 0;
    private const FINGERPRINT = 1;
    private const ANSWER = 2;
    private const REVEAL = 3;
    private const CODE_OK = 4;
    private const SAVED = 5;

    private const KEY_SIZE = 64;
    private const NONCE_SIZE = 16;
    private const FINGERPRINT_SIZE = 21;
    private const TAG_SIZE = 16; // 14 bytes to check, 2 for the radio number
    private const MAX_TRIES = 3;

    var state as Number = PairState.TALKING;
    var code as String = "";
    //! False until the other watch has been heard
    var isConnected as Boolean = false;
    //! Where the other watch transmits from now on
    var friendNumber as Number = 0;

    private var _shows as Boolean;
    private var _myNumber as Number;
    private var _keyPair as Cryptography.KeyPair;
    private var _publicKey as ByteArray;
    private var _nonce as ByteArray;
    private var _secret as ByteArray? = null;
    private var _fingerprint as ByteArray? = null;
    private var _parts as Dictionary<Number, ByteArray?> = {} as Dictionary<Number, ByteArray?>;
    private var _stage as Number;
    private var _data as ByteArray = []b;
    private var _next as Number = 0;
    private var _tries as Number = 0;

    //! shows: this watch shows the code, the other one is where it is entered
    function initialize(shows as Boolean, myNumber as Number) {
        _shows = shows;
        _myNumber = myNumber;
        _keyPair = new Cryptography.KeyPair({ :algorithm => Cryptography.KEY_PAIR_ELLIPTIC_CURVE_SECP256R1 });
        _publicKey = _keyPair.getPublicKey().getBytes();
        _nonce = Cryptography.randomBytes(NONCE_SIZE);
        _stage = HERE;
        if (_publicKey.size() != KEY_SIZE) {
            state = PairState.FAILED; // not the format this was written for
        } else if (shows) {
            say(FINGERPRINT, fingerprintOf(_publicKey, _nonce));
        }
    }

    private function say(stage as Number, data as ByteArray) as Void {
        _stage = stage;
        _data = data;
        _next = 0;
    }

    private function fingerprintOf(key as ByteArray, nonce as ByteArray) as ByteArray {
        return Keys.sha256(join(key, nonce)).slice(0, FINGERPRINT_SIZE);
    }

    private function join(a as ByteArray, b as ByteArray) as ByteArray {
        var result = []b;
        result.addAll(a);
        result.addAll(b);
        return result;
    }

    //! The current message in parts of 7 bytes, over and over until the other side moves on
    function nextPacket() as Array<Number> {
        var packet = [(_stage << 4) | _next] as Array<Number>;
        for (var i = _next * 7; i < _next * 7 + 7; i++) {
            packet.add(i < _data.size() ? _data[i] & 0xFF : 0);
        }
        _next++;
        if (_next * 7 >= _data.size()) {
            _next = 0;
        }
        return packet;
    }

    function onPacket(packet as Array<Number>) as Void {
        if (packet.size() != 8 || state == PairState.FAILED) {
            return;
        }
        isConnected = true;
        var stage = packet[0] >> 4;
        var expected = expectedStage();
        if (stage != expected) {
            return; // repeated, or not our turn yet
        }
        var size = sizeOf(stage);
        var index = packet[0] & 0x0F;
        if (index * 7 >= size) {
            return;
        }
        var part = []b;
        for (var i = 1; i < 8; i++) {
            part.add(packet[i]);
        }
        _parts.put(index, part);
        var data = []b;
        for (var i = 0; i * 7 < size; i++) {
            var known = _parts[i];
            if (known == null) {
                return;
            }
            data.addAll(known);
        }
        _parts = {} as Dictionary<Number, ByteArray?>;
        onMessage(stage, data.slice(0, size));
    }

    private function expectedStage() as Number {
        if (_shows) {
            if (_stage == FINGERPRINT) {
                return ANSWER;
            }
            return state == PairState.CODE ? CODE_OK : -1;
        }
        if (_stage == HERE) {
            return FINGERPRINT;
        }
        if (_stage == ANSWER && state == PairState.TALKING) {
            return REVEAL;
        }
        return _stage == CODE_OK && state != PairState.DONE ? SAVED : -1;
    }

    private function sizeOf(stage as Number) as Number {
        if (stage == FINGERPRINT) {
            return FINGERPRINT_SIZE;
        }
        if (stage == ANSWER) {
            return KEY_SIZE;
        }
        return stage == REVEAL ? KEY_SIZE + NONCE_SIZE : TAG_SIZE;
    }

    private function onMessage(stage as Number, data as ByteArray) as Void {
        if (stage == FINGERPRINT) {
            _fingerprint = data;
            say(ANSWER, _publicKey);
        } else if (stage == ANSWER) {
            agree(data, _publicKey, _nonce, data);
            say(REVEAL, join(_publicKey, _nonce));
        } else if (stage == REVEAL) {
            var key = data.slice(0, KEY_SIZE);
            var nonce = data.slice(KEY_SIZE, KEY_SIZE + NONCE_SIZE);
            var fingerprint = _fingerprint;
            if (fingerprint == null || !Keys.isSame(fingerprint, fingerprintOf(key, nonce))) {
                state = PairState.FAILED;
                return;
            }
            agree(key, key, nonce, _publicKey);
        } else if (Keys.isSame(data, proof(stage, Envelope.numberAt(data, TAG_SIZE - 2, 2)))) {
            friendNumber = Envelope.numberAt(data, TAG_SIZE - 2, 2);
            state = stage == CODE_OK ? PairState.ASK : PairState.DONE;
        }
    }

    //! showsKey and nonce belong to the watch that shows the code, entersKey to the other
    private function agree(theirKey as ByteArray, showsKey as ByteArray, nonce as ByteArray, entersKey as ByteArray) as Void {
        try {
            var agreement = new Cryptography.KeyAgreement({
                :protocol => Cryptography.KEY_AGREEMENT_ECDH,
                :privateKey => _keyPair.getPrivateKey()
            });
            // The SDK declares this parameter as HashAlgorithm, but documents and needs KEY_PAIR_*
            var curve = Cryptography.KEY_PAIR_ELLIPTIC_CURVE_SECP256R1 as Object as Cryptography.HashAlgorithm;
            agreement.addKey(Cryptography.createPublicKey(curve, theirKey));
            var transcript = Keys.sha256(join(join(showsKey, nonce), entersKey));
            var shared = agreement.generateSecret();
            _secret = Keys.sha256(join(join(Keys.fromText("HeartLink pair 1"), shared), transcript));
            code = codeOf(transcript);
            state = PairState.CODE;
        } catch (e) {
            state = PairState.FAILED; // not a valid key
        }
    }

    static function codeOf(transcript as ByteArray) as String {
        var number = 0;
        for (var i = 0; i < 4; i++) {
            number = (number << 8) | (transcript[i] & 0xFF);
        }
        return ((number & 0x7FFFFFFF) % 1000000).format("%06d");
    }

    //! Only the holder of the same secret can make this. The number goes with it unchanged.
    private function proof(stage as Number, number as Number) as ByteArray {
        var data = []b;
        data.addAll(_secret as ByteArray);
        data.add(stage);
        Envelope.addNumber(data, number, 2);
        var result = Keys.sha256(data).slice(0, TAG_SIZE - 2);
        Envelope.addNumber(result, number, 2);
        return result;
    }

    //! The user has entered the code of the other watch. Returns true if it is right.
    function enter(typed as String) as Boolean {
        if (_shows || state != PairState.CODE) {
            return false;
        }
        if (typed.equals(code)) {
            say(CODE_OK, proof(CODE_OK, _myNumber));
            state = PairState.ASK; // now the other user confirms
            return true;
        }
        _tries++;
        if (_tries >= MAX_TRIES) {
            state = PairState.FAILED;
        }
        return false;
    }

    //! On the watch that shows the code: the user has seen that the friend's watch took it
    function accept() as Void {
        if (_shows && state == PairState.ASK) {
            say(SAVED, proof(SAVED, _myNumber));
            state = PairState.DONE;
        }
    }

    //! The new friend secret, once state is DONE
    function getSecret() as ByteArray? {
        return state == PairState.DONE ? _secret : null;
    }
}

//! Carries a PairExchange over the radio
class Pairing {
    private const CHANNEL_NUMBER = 0x4C48;
    private const SHOWS_TYPE = 73;
    private const ENTERS_TYPE = 74;
    private const EXPIRES_MS = 180000;

    var shows as Boolean;
    var radio as Radio;
    var exchange as PairExchange;
    private var _startedAt as Number;
    private var _heardAt as Number? = null;
    private var _now as Number;

    function initialize(isShowing as Boolean, myNumber as Number, now as Number) {
        shows = isShowing;
        exchange = new PairExchange(isShowing, myNumber);
        _startedAt = now;
        _now = now;
        radio = new Radio(CHANNEL_NUMBER, isShowing ? SHOWS_TYPE : ENTERS_TYPE,
            isShowing ? ENTERS_TYPE : SHOWS_TYPE, method(:onPacket), now);
    }

    function tick(now as Number) as Void {
        _now = now;
        if (exchange.state != PairState.DONE && now - _startedAt > EXPIRES_MS) {
            exchange.state = PairState.FAILED;
        }
        var heardAt = _heardAt;
        if (radio.tick(now, heardAt != null && now - heardAt < 5000)) {
            radio.send(now, exchange.nextPacket());
        }
    }

    function onPacket(packet as Array<Number>) as Void {
        _heardAt = _now;
        exchange.onPacket(packet);
    }
}
