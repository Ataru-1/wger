import Toybox.Cryptography;
import Toybox.Lang;
import Toybox.StringUtil;

//! Watch to watch over ANT, without phone or server. Both watches do the same: transmit on one
//! channel and listen on another. The friend secret gives the channel number, so they find each other.
class DirectLink {
    private const DEVICE_TYPE = 72;
    private const ACTIVE_MS = 8000;
    private const NAME_PARTS = 8;

    // What the friend sent last. Link reads these.
    var heardAt as Number? = null;
    var rate as Number = 0;
    var tapId as Number = 0;
    var tapRate as Number = 0;
    var ackId as Number = 0;
    var name as String = "";

    var radio as Radio;
    private var _session as DirectSession;
    private var _myName as Array<Number>;
    private var _nameParts as Array<Number?>;
    private var _now as Number;
    private var _slot as Number = 0;

    function initialize(root as ByteArray, myName as String, now as Number) {
        radio = new Radio(Keys.channelNumber(root), DEVICE_TYPE, DEVICE_TYPE, method(:onPacket), now);
        _session = new DirectSession(root, Cryptography.randomBytes(Keys.SALT_SIZE));
        _nameParts = new [NAME_PARTS] as Array<Number?>;
        // Drop whole characters until the name fits
        var bytes = myName.toUtf8Array();
        while (bytes.size() > NAME_PARTS * 2) {
            myName = myName.substring(0, myName.length() - 1) as String;
            bytes = myName.toUtf8Array();
        }
        _myName = bytes;
        _now = now;
    }

    //! The friend is in radio range
    function isActive(now as Number) as Boolean {
        var at = heardAt;
        return at != null && now - at < ACTIVE_MS;
    }

    //! Call often. myTapRate and myTapId are my tap that the friend has not confirmed yet, id 0 = none.
    function tick(now as Number, myRate as Number?, myTapRate as Number, myTapId as Number) as Void {
        _now = now;
        if (radio.tick(now, isActive(now))) {
            radio.send(now, nextPacket(myRate, myTapRate, myTapId));
        }
    }

    //! Of 8 packets 2 are a hello, 1 is a part of the name, the rest are rate and tap
    private function nextPacket(myRate as Number?, myTapRate as Number, myTapId as Number) as Array<Number> {
        if (_session.isUsedUp()) {
            _session.renew(Cryptography.randomBytes(Keys.SALT_SIZE));
        }
        var slot = _slot;
        _slot = (_slot + 1) % (8 * NAME_PARTS);
        if (slot % 4 == 0) {
            return _session.hello();
        }
        var message = DirectMessage.pack(DirectMessage.STATUS, myRate == null ? 0 : myRate, tapId);
        if (slot % 8 == 3) {
            var index = slot / 8;
            message = DirectMessage.packName(index, nameByte(index * 2), nameByte(index * 2 + 1));
        } else if (myTapId != 0 && slot % 4 == 2) {
            message = DirectMessage.pack(DirectMessage.TAP, myTapRate, myTapId);
        }
        var packet = _session.seal(message);
        return packet != null ? packet : _session.hello();
    }

    private function nameByte(index as Number) as Number {
        return index < _myName.size() ? _myName[index] & 0xFF : 0;
    }

    function onPacket(packet as Array<Number>) as Void {
        var message = _session.open(packet);
        if (message == null) {
            return;
        }
        heardAt = _now;
        var kind = DirectMessage.kindOf(message);
        if (kind == DirectMessage.STATUS) {
            rate = DirectMessage.rateOf(message);
            ackId = DirectMessage.idOf(message);
        } else if (kind == DirectMessage.TAP) {
            tapRate = DirectMessage.rateOf(message);
            tapId = DirectMessage.idOf(message);
        } else if (kind == DirectMessage.NAME) {
            readName(message);
        }
    }

    private function readName(message as Number) as Void {
        var index = (message >> 16) & 0x3F;
        if (index >= NAME_PARTS) {
            return;
        }
        _nameParts[index] = message & 0xFFFF;
        var bytes = [] as Array<Number>;
        for (var i = 0; i < NAME_PARTS; i++) {
            var part = _nameParts[i];
            if (part == null) {
                return; // not complete yet
            }
            if ((part >> 8) != 0) {
                bytes.add(part >> 8);
            }
            if ((part & 0xFF) != 0) {
                bytes.add(part & 0xFF);
            }
        }
        try {
            name = bytes.size() > 0 ? StringUtil.utf8ArrayToString(bytes) as String : "";
        } catch (e) {
            // Parts of an old and a new name. The next round is right.
        }
    }
}
