import Toybox.Lang;
import Toybox.UserProfile;

module Alert {
    const NONE = 0;
    const SLOW_DOWN = 1;  // running, above the limit
    const GOOD_PACE = 2;  // running, below again
    const EASE_OFF = 3;   // not running, but there was movement just before
    const REST = 4;       // high without movement
    const HELP = 5;       // still high after several minutes of rest
}

//! Decides when to warn about a high heart rate. No diagnosis: it only knows a number and a limit.
class HeartGuard {
    private const SUSTAINED_MS = 25000;
    private const RECOVERED_MS = 10000;
    private const MISSING_MS = 5000;
    private const RUN_MARGIN = 5;
    private const REST_MARGIN = 10;
    private const RUN_COOLDOWN_MS = 180000;
    private const REST_COOLDOWN_MS = 600000;
    private const MOVED_MS = 300000;
    private const HELP_MS = 300000;

    private var _running as Boolean = false;
    private var _isHigh as Boolean = false;
    private var _highSince as Number = 0;
    private var _alerted as Boolean = false; // in this high phase
    private var _helped as Boolean = false;
    private var _above as Number = 0;
    private var _below as Number = 0;
    private var _missing as Number = 0;
    private var _lastAt as Number? = null;
    private var _lastAlertAt as Number? = null;

    function initialize() {
    }

    private function reset() as Void {
        _isHigh = false;
        _alerted = false;
        _helped = false;
        _above = 0;
        _below = 0;
    }

    //! Call about once a second or more often. limit 0 = off. movedAt: last time the user moved.
    function tick(now as Number, hr as Number?, running as Boolean, limit as Number, movedAt as Number) as Number {
        var lastAt = _lastAt;
        var step = lastAt == null ? 0 : now - lastAt;
        _lastAt = now;
        if (running != _running) {
            _running = running;
            _lastAlertAt = null;
            reset();
        }
        if (limit <= 0) {
            reset();
            return Alert.NONE;
        }
        if (hr == null || step > MISSING_MS) {
            // A short gap changes nothing. After a long one we start from zero.
            _missing += step;
            if (_missing > MISSING_MS) {
                reset();
            }
            return Alert.NONE;
        }
        _missing = 0;
        if (!_isHigh) {
            // One low reading does not hide a high rate, one spike does not make one
            _above += hr > limit ? step : -3 * step;
            if (_above < 0) {
                _above = 0;
            }
            if (_above < SUSTAINED_MS) {
                return Alert.NONE;
            }
            _isHigh = true;
            _highSince = now;
            _below = 0;
            return warn(now, movedAt);
        }
        _below = hr <= limit - (running ? RUN_MARGIN : REST_MARGIN) ? _below + step : 0;
        if (_below >= RECOVERED_MS) {
            var tell = running && _alerted;
            reset();
            return tell ? Alert.GOOD_PACE : Alert.NONE;
        }
        if (!running && !_helped && now - _highSince >= HELP_MS && now - movedAt >= HELP_MS) {
            _helped = true;
            _lastAlertAt = now;
            return Alert.HELP;
        }
        // Running: repeat while it stays high. Resting: once is enough.
        return (running || !_alerted) && !_helped ? warn(now, movedAt) : Alert.NONE;
    }

    //! The warning for now, unless the last one was only a little while ago
    private function warn(now as Number, movedAt as Number) as Number {
        var lastAlertAt = _lastAlertAt;
        if (lastAlertAt != null && now - lastAlertAt < (_running ? RUN_COOLDOWN_MS : REST_COOLDOWN_MS)) {
            return Alert.NONE;
        }
        _lastAlertAt = now;
        _alerted = true;
        if (_running) {
            return Alert.SLOW_DOWN;
        }
        return now - movedAt < MOVED_MS ? Alert.EASE_OFF : Alert.REST;
    }

    //! The limit for a run when the user has not set one: the top of zone 4 of the user's own
    //! running zones in Garmin, or 165 if the watch does not say
    static function autoRunLimit() as Number {
        if (UserProfile has :getHeartRateZones) {
            var zones = UserProfile.getHeartRateZones(UserProfile.HR_ZONE_SPORT_RUNNING);
            if (zones != null && zones.size() >= 5 && zones[4] >= 100 && zones[4] <= 230) {
                return zones[4];
            }
        }
        return 165;
    }
}
