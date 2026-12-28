import Toybox.Ant;
import Toybox.Cryptography;
import Toybox.Lang;

//! One ANT channel. It is on the public network: Garmin does not let apps transmit on ANT+.
class RadioChannel extends Ant.GenericChannel {
    private const FREQUENCY = 76; // 2476 MHz: beside the usual Wi-Fi and Bluetooth advertising channels
    private const PERIOD = 8192;  // 4 packets a second
    private const CLOSE_WAIT_MS = 3000;

    private var _onPacket as Method?;
    private var _isOpen as Boolean = false;
    private var _closingAt as Number? = null;

    //! With onPacket the channel listens, with null it transmits. Throws if no channel is free.
    function initialize(number as Number, deviceType as Number, transmissionType as Number, onPacket as Method?) {
        _onPacket = onPacket;
        GenericChannel.initialize(method(:onAntMessage), new Ant.ChannelAssignment(
            onPacket == null ? Ant.CHANNEL_TYPE_TX_NOT_RX : Ant.CHANNEL_TYPE_RX_NOT_TX,
            Ant.NETWORK_PUBLIC));
        GenericChannel.setDeviceConfig(new Ant.DeviceConfig({
            :deviceNumber => number,
            :deviceType => deviceType,
            :transmissionType => transmissionType,
            :messagePeriod => PERIOD,
            :radioFrequency => FREQUENCY,
            :searchTimeoutLowPriority => 12, // 30 s, the longest allowed. Then it closes by itself.
            :searchThreshold => 0
        }));
    }

    //! Open the channel if it is closed. Returns false if it hangs and has to be replaced.
    function keepOpen(now as Number) as Boolean {
        var closingAt = _closingAt;
        if (closingAt != null) {
            return now - closingAt < CLOSE_WAIT_MS;
        }
        if (!_isOpen) {
            _isOpen = true;
            GenericChannel.open();
        }
        return true;
    }

    //! Close, and let keepOpen() open it again: a new start time for the transmitter
    function restart(now as Number) as Void {
        if (_isOpen && _closingAt == null) {
            _closingAt = now;
            GenericChannel.close();
        }
    }

    function sendPacket(packet as Array<Number>) as Void {
        if (_isOpen && _closingAt == null) {
            var message = new Ant.Message();
            message.setPayload(packet);
            GenericChannel.sendBroadcast(message);
        }
    }

    function onAntMessage(message as Ant.Message) as Void {
        var payload = message.getPayload();
        if (message.messageId == Ant.MSG_ID_BROADCAST_DATA) {
            var onPacket = _onPacket;
            if (onPacket != null) {
                var packet = [] as Array<Number>;
                for (var i = 0; i < payload.size(); i++) {
                    packet.add(payload[i] & 0xFF);
                }
                onPacket.invoke(packet);
            }
        } else if (message.messageId == Ant.MSG_ID_CHANNEL_RESPONSE_EVENT
            && (payload[0] & 0xFF) == Ant.MSG_ID_RF_EVENT
            && (payload[1] & 0xFF) == Ant.MSG_CODE_EVENT_CHANNEL_CLOSED) {
            _isOpen = false;
            _closingAt = null;
        }
    }
}

//! A transmitter and a receiver that look after themselves: open, reopen, replace when stuck.
class Radio {
    private const SEND_MS = 250;
    private const LISTEN_HANG_MS = 45000; // longer than the search timeout

    //! How often in a row the radio could not be started
    var failures as Number = 0;

    private var _number as Number;
    private var _sendType as Number;
    private var _listenType as Number;
    private var _onPacket as Method;
    private var _transmitter as RadioChannel? = null;
    private var _listener as RadioChannel? = null;
    private var _startAt as Number;
    private var _sendAt as Number;
    private var _restartAt as Number;
    private var _quietSince as Number;

    function initialize(number as Number, sendType as Number, listenType as Number, onPacket as Method, now as Number) {
        _number = number;
        _sendType = sendType;
        _listenType = listenType;
        _onPacket = onPacket;
        _startAt = now;
        _sendAt = now;
        _restartAt = now;
        _quietSince = now;
    }

    //! Call often. Returns true when it is time to send() the next packet.
    function tick(now as Number, hearsFriend as Boolean) as Boolean {
        try {
            if (_transmitter == null && now - _startAt >= 0) {
                start(now);
            }
            var transmitter = _transmitter;
            var listener = _listener;
            if (transmitter == null || listener == null) {
                return false;
            }
            if (hearsFriend) {
                _quietSince = now;
                _restartAt = now + randomWait();
            } else if (now - _restartAt >= 0) {
                // Two watches that transmit at the same instant are deaf to each other.
                // Start again at a random time until we hear the friend.
                transmitter.restart(now);
                _restartAt = now + randomWait();
            }
            var healthy = transmitter.keepOpen(now);
            healthy = listener.keepOpen(now) && healthy;
            if (!healthy || now - _quietSince > LISTEN_HANG_MS) {
                stop();
                _startAt = now + 1000;
                return false;
            }
            if (now - _sendAt >= 0) {
                _sendAt = now + SEND_MS;
                return true;
            }
        } catch (e) {
            fail(now);
        }
        return false;
    }

    function send(now as Number, packet as Array<Number>) as Void {
        var transmitter = _transmitter;
        if (transmitter == null) {
            return;
        }
        try {
            transmitter.sendPacket(packet);
            failures = 0;
        } catch (e) {
            fail(now);
        }
    }

    //! No free channel, or no ANT for apps on this watch. Try again later.
    private function fail(now as Number) as Void {
        stop();
        failures++;
        _startAt = now + (failures < 6 ? failures * 5000 : 30000);
    }

    private function start(now as Number) as Void {
        // The high half differs between the two watches (nearly always), 1 is "independent channel"
        var transmissionType = ((Cryptography.randomBytes(1)[0] & 0x0F) << 4) | 0x11;
        _transmitter = new RadioChannel(_number, _sendType, transmissionType, null);
        _listener = new RadioChannel(_number, _listenType, 0, _onPacket); // 0 = any transmission type
        _restartAt = now + randomWait();
        _quietSince = now;
    }

    //! Give both channels back
    function stop() as Void {
        var transmitter = _transmitter;
        var listener = _listener;
        _transmitter = null;
        _listener = null;
        if (transmitter != null) {
            transmitter.release();
        }
        if (listener != null) {
            listener.release();
        }
    }

    //! 12 to 25 seconds
    private function randomWait() as Number {
        return 12000 + (Cryptography.randomBytes(1)[0] & 0xFF) * 50;
    }
}
