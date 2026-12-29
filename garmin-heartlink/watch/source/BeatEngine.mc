import Toybox.Attention;
import Toybox.Lang;

//! Turns a heart rate, or real beat-to-beat intervals when there are some, into single beats.
//! Driven by the one app timer, so a beat is on time to within one tick (50 ms) and does not drift.
class BeatEngine {
    private var _beatAt as Number = 0;
    private var _interval as Number = 0;
    private var _beating as Boolean = false;
    private var _queue as Array<Number> = [] as Array<Number>;

    //! Size of the heart right now: 0 rest, 1 second thump, 2 first thump
    var frame as Number = 0;

    function initialize() {
    }

    //! Add measured intervals (ms). Keeps only the newest few so that we never lag far behind.
    function push(intervals as Array<Number>, keep as Number) as Void {
        _queue.addAll(intervals);
        if (_queue.size() > keep) {
            _queue = _queue.slice(_queue.size() - keep, null) as Array<Number>;
        }
    }

    function reset() as Void {
        _queue = [] as Array<Number>;
        _beating = false;
        frame = 0;
    }

    //! Advance to time now. Returns true when a new beat starts. A null rate stops the heart.
    function tick(now as Number, bpm as Number?) as Boolean {
        if (bpm == null) {
            reset();
            return false;
        }
        var started = false;
        if (!_beating) {
            _beating = true;
            _beatAt = now;
            started = true;
        } else if (now - _beatAt >= _interval) {
            _beatAt += _interval;
            if (now - _beatAt > 250) {
                _beatAt = now; // the app was held up: skip the missed beats
            }
            started = true;
        }
        if (started) {
            _interval = nextInterval(bpm);
        }
        var age = now - _beatAt;
        if (_interval < 400) {
            frame = (age < 120) ? 2 : 0;
        } else if (age < 120) {
            frame = 2;
        } else {
            frame = (age >= 180 && age < 300) ? 1 : 0;
        }
        return started;
    }

    private function nextInterval(bpm as Number) as Number {
        if (_queue.size() > 0) {
            var next = _queue[0];
            _queue = _queue.slice(1, null) as Array<Number>;
            return next;
        }
        return 60000 / bpm;
    }

    //! "Lub-dub" for the beat that has just started. Takes at most 210 ms, or 150 ms for a fast
    //! heart, so it is over before the next beat even at 250 bpm (240 ms). Returns how long it takes.
    function vibrate() as Number {
        if (!Buzz.isOn || !(Attention has :vibrate)) {
            return 0;
        }
        if (_interval < 400) {
            Attention.vibrate([
                new Attention.VibeProfile(100, 60),
                new Attention.VibeProfile(0, 50),
                new Attention.VibeProfile(60, 40)
            ] as Array<Attention.VibeProfile>);
            return 150;
        } else {
            Attention.vibrate([
                new Attention.VibeProfile(100, 70),
                new Attention.VibeProfile(0, 90),
                new Attention.VibeProfile(60, 50)
            ] as Array<Attention.VibeProfile>);
            return 210;
        }
    }
}
