import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.Lang;
import Toybox.Position;

//! Records a run as a normal Garmin activity.
class RunSession {
    private var _session as ActivityRecording.Session? = null;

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

    function pause() as Void {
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
