import Toybox.ActivityMonitor;
import Toybox.Background;
import Toybox.Lang;
import Toybox.Notifications;
import Toybox.System;
import Toybox.Time;
import Toybox.UserProfile;

//! Has the user been sitting for long, and is it a good time to say so?
(:background)
module MoveReminder {
    //! 0 to 5, from Garmin's own move bar
    function level() as Number {
        var level = ActivityMonitor.getInfo().moveBarLevel;
        return level == null ? 0 : level;
    }

    //! Asleep by the user's usual hours, or Do Not Disturb is on
    function isQuietTime() as Boolean {
        var settings = System.getDeviceSettings();
        if ((settings has :doNotDisturb) && settings.doNotDisturb) {
            return true;
        }
        var profile = UserProfile.getProfile();
        var sleep = profile.sleepTime;
        var wake = profile.wakeTime;
        var clock = System.getClockTime();
        var time = clock.hour * 3600 + clock.min * 60;
        if (sleep == null || wake == null) {
            return time < 8 * 3600 || time >= 22 * 3600;
        }
        return isBetween(time, sleep.value(), wake.value());
    }

    //! Also right when the night goes over midnight
    function isBetween(time as Number, from as Number, to as Number) as Boolean {
        return from <= to ? (time >= from && time < to) : (time >= from || time < to);
    }

    function isDue() as Boolean {
        return level() > ActivityMonitor.MOVE_BAR_LEVEL_MIN && !isQuietTime();
    }

    //! Look once an hour while the app is closed, or never
    function schedule(on as Boolean) as Void {
        if (on) {
            Background.registerForTemporalEvent(new Time.Duration(3600));
        } else {
            Background.deleteTemporalEvent();
        }
    }
}

//! Runs for a moment once an hour while the app is closed, if the user has asked for it
(:background)
class MoveService extends System.ServiceDelegate {
    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() as Void {
        if ((Toybox has :Notifications) && MoveReminder.isDue()) {
            // Plain text: resources of the app are not loaded here
            Notifications.showNotification("Time to move", "A short walk is enough", {});
        }
        Background.exit(null);
    }
}
