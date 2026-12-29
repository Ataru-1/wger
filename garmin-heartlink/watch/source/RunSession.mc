import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.Lang;
import Toybox.Position;

//! Records a run as a normal Garmin activity.
class RunSession {
    private const PACE_SECONDS = 8;
    private const PACE_FROM = 3; // values before a pace is shown
    private const SLOWEST = 1000 / 1200.0; // meters per second: 20 minutes for a kilometer

    private var _session as ActivityRecording.Session? = null;
    private var _speeds as Array<Float> = [] as Array<Float>; // the last seconds
    private var _wasSlow as Boolean = false;

    function initialize() {
    }

    //! True from start until save or discard, also while paused
    function isActive() as Boolean {
        return _session != null;
    }

    //! Start a new run. Returns false if the watch refuses, e.g. another activity is recording.
    function start() as Boolean {
        try {
            var session = ActivityRecording.createSession({
                :name => "Heart Link",
                :sport => Activity.SPORT_RUNNING,
                :subSport => Activity.SUB_SPORT_GENERIC
            });
            Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
            if (session.start()) {
                _session = session;
                return true;
            }
            session.discard();
        } catch (e) {
            // reported to the user by the caller
        }
        stopGps();
        return false;
    }

    function isPaused() as Boolean {
        var session = _session;
        return session != null && !session.isRecording();
    }

    //! Once a second: collect the speed for the pace
    function tick() as Void {
        var info = Activity.getActivityInfo();
        var speed = info != null && isActive() && !isPaused() ? info.currentSpeed : null;
        if (speed == null) {
            _speeds = [] as Array<Float>;
            _wasSlow = false;
        } else if (speed < SLOWEST) {
            // One slow value may be an error, two mean standing
            if (_wasSlow) {
                _speeds = [] as Array<Float>;
            }
            _wasSlow = true;
        } else {
            _wasSlow = false;
            _speeds.add(speed);
            if (_speeds.size() > PACE_SECONDS) {
                _speeds = _speeds.slice(1, null) as Array<Float>;
            }
        }
    }

    //! Seconds for a kilometer over the last seconds, in steps of 5. Null: standing, paused, no GPS.
    function getPace() as Number? {
        var count = _speeds.size();
        if (count < PACE_FROM) {
            return null;
        }
        var sum = 0.0;
        for (var i = 0; i < count; i++) {
            sum += _speeds[i];
        }
        return Pace.fromCode((1000 * count / sum / Pace.STEP + 0.5).toNumber());
    }

    //! Seconds for a kilometer in the whole run without its pauses, or null while it is too short
    function getAveragePace() as Float? {
        var meters = getDistance();
        if (meters == null || meters < 100) {
            return null;
        }
        var seconds = getTimerMs() / meters;
        return seconds > 0 && seconds <= 1200 ? seconds : null;
    }

    function pause() as Void {
        _speeds = [] as Array<Float>;
        var session = _session;
        if (session != null) {
            session.stop();
        }
    }

    function resume() as Void {
        var session = _session;
        if (session != null) {
            session.start();
        }
    }

    function finish(save as Boolean) as Void {
        var session = _session;
        _session = null;
        _speeds = [] as Array<Float>;
        if (session == null) {
            return;
        }
        if (session.isRecording()) {
            session.stop();
        }
        if (save) {
            session.save();
        } else {
            session.discard();
        }
        stopGps();
    }

    //! The app is closing with a run open. Keep it unless it is too short to matter.
    function finishOnExit() as Void {
        finish(getTimerMs() >= 60000);
    }

    function getTimerMs() as Number {
        var info = Activity.getActivityInfo();
        if (_session == null || info == null) {
            return 0;
        }
        var time = info.timerTime;
        return time == null ? 0 : time;
    }

    //! Meters, or null before the watch has a distance
    function getDistance() as Float? {
        var info = Activity.getActivityInfo();
        if (_session == null || info == null) {
            return null;
        }
        return info.elapsedDistance;
    }

    //! GPS must be on for the recorded distance and map. The position itself is not used or sent.
    function onPosition(info as Position.Info) as Void {
    }

    private function stopGps() as Void {
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
    }
}
